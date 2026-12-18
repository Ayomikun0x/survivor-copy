// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {FHE, ebool, euint8, euint64, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @title SurvivorCopy — private copy trading, gated by survivorship, proven by PnL bucket.
/// @notice Different angle from encrypted-intent copy trading (e.g. CopyX):
///         1. SURVIVORSHIP GATE (public): a leader trade is only copied into ground that has
///            demonstrably stayed alive — 48 consecutive hourly bars with volume z-score
///            above -1. Dead-ground trades are refused onchain and counted, not copied.
///            (Rule + ablation evidence: see README, from the author's survivorship research.)
///         2. PRIVATE POSITIONS (encrypted): follower allocations, copied position sizes and
///            the leader's running PnL index are euint64 ciphertexts. Nobody — not other
///            followers, not the leader, not an observer — sees anyone's size.
///         3. PnL PROOF (selective reveal): at epoch close the contract makes ONLY a
///            return bucket publicly decryptable (0: < -10%, 1: -10%..0%, 2: 0%..+10%,
///            3: >= +10%) plus a profitable flag. Exact PnL, sizes and positions stay sealed.
/// @dev MVP limits are stated in docs/LIMITS.md. Settlement return and survival attestations
///      come from a keeper in this MVP; both are public inputs anyone can audit/replace
///      with an oracle. No real funds: designed for BSC testnet (chain 97) cUSDT-style units.
contract SurvivorCopy is ZamaBscConfig {
    uint64 public constant BPS = 10_000;
    uint64 public constant MAX_SIZE_BPS = 2_500; // 25% notional cap, from the survivorship rules
    uint32 public constant MIN_ALIVE_BARS = 48; // two full days of hourly bars
    int32 public constant MIN_VOLUME_Z_X100 = -100; // z-score must stay above -1.00
    uint256 public constant MAX_FOLLOWERS = 50; // MVP loop bound

    address public immutable keeper;

    struct Survival {
        uint32 aliveBars;
        int32 volumeZX100;
        uint64 updatedAt;
        bool attested;
    }

    struct Leader {
        bool registered;
        uint64 epoch;
        uint64 tradesCopied;
        uint64 tradesRefused; // dead-ground refusals — the gate's public track record
        euint64 pnlIndex; // encrypted, starts at 10_000 (= 0% epoch return)
        address[] followers;
    }

    struct Follower {
        bool active;
        euint64 allocation; // encrypted capital allocated to the leader
        euint64 position; // encrypted copied notional of the latest trade
        euint64 equityIndex; // encrypted, mirrors leader pnlIndex while following
    }

    struct EpochProof {
        uint64 epoch;
        uint64 closedAt;
        uint64 tradesCopied;
        uint64 tradesRefused;
        euint8 returnBucket; // publicly decryptable at close; exact index never revealed
        ebool profitable; // publicly decryptable at close
    }

    mapping(bytes32 => Survival) public survivalOf; // asset id => attestation
    mapping(address => Leader) private _leaders;
    mapping(address => mapping(address => Follower)) private _followers; // leader => follower
    mapping(address => EpochProof[]) private _proofs;

    event LeaderRegistered(address indexed leader);
    event SurvivalAttested(bytes32 indexed asset, uint32 aliveBars, int32 volumeZX100, bool survived);
    event Followed(address indexed leader, address indexed follower);
    event Unfollowed(address indexed leader, address indexed follower);
    event TradeCopied(address indexed leader, bytes32 indexed asset, uint256 followers);
    event TradeRefusedDeadGround(address indexed leader, bytes32 indexed asset, uint32 aliveBars, int32 volumeZX100);
    event TradeSettled(address indexed leader, bytes32 indexed asset);
    event EpochClosed(address indexed leader, uint64 indexed epoch);

    error NotKeeper();
    error NotLeader();
    error LeaderNotRegistered();
    error AlreadyFollowing();
    error NotFollowing();
    error TooManyFollowers();
    error ZeroAddress();

    constructor(address keeper_) {
        if (keeper_ == address(0)) revert ZeroAddress();
        keeper = keeper_;
    }

    // ------------------------------------------------------------- leaders
    function registerLeader() external {
        Leader storage l = _leaders[msg.sender];
        if (l.registered) revert LeaderNotRegistered(); // already registered
        l.registered = true;
        l.epoch = 1;
        l.pnlIndex = FHE.asEuint64(BPS);
        FHE.allowThis(l.pnlIndex);
        FHE.allow(l.pnlIndex, msg.sender);
        emit LeaderRegistered(msg.sender);
    }

    function isLeader(address who) external view returns (bool) {
        return _leaders[who].registered;
    }

    function leaderStats(address who)
        external
        view
        returns (bool registered, uint64 epoch, uint64 tradesCopied, uint64 tradesRefused, uint256 followers)
    {
        Leader storage l = _leaders[who];
        return (l.registered, l.epoch, l.tradesCopied, l.tradesRefused, l.followers.length);
    }

    // ------------------------------------------------- survivorship gate
    /// @notice Keeper attests the public survival measurements for an asset/pool.
    /// @dev Measurements are public market data (hourly volume series); the keeper is a
    ///      convenience in the MVP, not a secrecy dependency. Anyone can recompute them.
    function attestSurvival(bytes32 asset, uint32 aliveBars, int32 volumeZX100) external {
        if (msg.sender != keeper) revert NotKeeper();
        survivalOf[asset] = Survival(aliveBars, volumeZX100, uint64(block.timestamp), true);
        emit SurvivalAttested(asset, aliveBars, volumeZX100, survived(asset));
    }

    function survived(bytes32 asset) public view returns (bool) {
        Survival storage s = survivalOf[asset];
        return s.attested && s.aliveBars >= MIN_ALIVE_BARS && s.volumeZX100 > MIN_VOLUME_Z_X100;
    }

    // ------------------------------------------------------------ followers
    /// @notice Follow a leader with an encrypted allocation. Size never appears onchain.
    function follow(address leader, externalEuint64 encAllocation, bytes calldata inputProof) external {
        Leader storage l = _leaders[leader];
        if (!l.registered) revert LeaderNotRegistered();
        Follower storage f = _followers[leader][msg.sender];
        if (f.active) revert AlreadyFollowing();
        if (l.followers.length >= MAX_FOLLOWERS) revert TooManyFollowers();

        euint64 allocation = FHE.fromExternal(encAllocation, inputProof);
        f.active = true;
        f.allocation = allocation;
        f.position = FHE.asEuint64(0);
        f.equityIndex = l.pnlIndex;
        FHE.allowThis(f.allocation);
        FHE.allow(f.allocation, msg.sender);
        FHE.allowThis(f.position);
        FHE.allow(f.position, msg.sender);
        FHE.allowThis(f.equityIndex);
        FHE.allow(f.equityIndex, msg.sender);
        l.followers.push(msg.sender);
        emit Followed(leader, msg.sender);
    }

    function unfollow(address leader) external {
        Follower storage f = _followers[leader][msg.sender];
        if (!f.active) revert NotFollowing();
        f.active = false;
        f.position = FHE.asEuint64(0);
        FHE.allowThis(f.position);
        FHE.allow(f.position, msg.sender);
        emit Unfollowed(leader, msg.sender);
    }

    // --------------------------------------------------------------- trades
    /// @notice Leader submits an encrypted size (bps of allocation). The survivorship gate
    ///         is checked in public first: dead ground is refused and counted, never copied.
    ///         If the ground survived, every follower's copied position is updated under
    ///         encryption, capped at 25% of their allocation.
    /// @return copied false if refused by the gate.
    function leaderTrade(bytes32 asset, externalEuint64 encSizeBps, bytes calldata inputProof)
        external
        returns (bool copied)
    {
        Leader storage l = _leaders[msg.sender];
        if (!l.registered) revert NotLeader();

        if (!survived(asset)) {
            Survival storage s = survivalOf[asset];
            l.tradesRefused += 1;
            emit TradeRefusedDeadGround(msg.sender, asset, s.aliveBars, s.volumeZX100);
            return false;
        }

        euint64 sizeBps = FHE.fromExternal(encSizeBps, inputProof);
        // Cap at 25% without revealing the requested size.
        ebool overCap = FHE.gt(sizeBps, FHE.asEuint64(MAX_SIZE_BPS));
        sizeBps = FHE.select(overCap, FHE.asEuint64(MAX_SIZE_BPS), sizeBps);
        FHE.allowThis(sizeBps);

        for (uint256 i = 0; i < l.followers.length; i++) {
            address who = l.followers[i];
            Follower storage f = _followers[msg.sender][who];
            if (!f.active) continue;
            // position = allocation * sizeBps / 10_000, all under encryption.
            euint64 notional = FHE.div(FHE.mul(f.allocation, sizeBps), BPS);
            f.position = notional;
            FHE.allowThis(f.position);
            FHE.allow(f.position, who);
        }
        l.tradesCopied += 1;
        emit TradeCopied(msg.sender, asset, l.followers.length);
        return true;
    }

    /// @notice Keeper settles a copied trade with its realised return, encrypted as an
    ///         offset bps value (10_000 = 0%, 10_500 = +5%, 9_700 = -3%).
    ///         The leader PnL index compounds under encryption; followers mirror it.
    function settleTrade(address leader, bytes32 asset, externalEuint64 encReturnOffsetBps, bytes calldata inputProof)
        external
    {
        if (msg.sender != keeper) revert NotKeeper();
        Leader storage l = _leaders[leader];
        if (!l.registered) revert LeaderNotRegistered();

        euint64 ret = FHE.fromExternal(encReturnOffsetBps, inputProof);
        // Sanity clamp: a single trade cannot claim worse than -50% or better than +50%.
        ret = FHE.select(FHE.lt(ret, FHE.asEuint64(5_000)), FHE.asEuint64(5_000), ret);
        ret = FHE.select(FHE.gt(ret, FHE.asEuint64(15_000)), FHE.asEuint64(15_000), ret);

        l.pnlIndex = FHE.div(FHE.mul(l.pnlIndex, ret), BPS);
        FHE.allowThis(l.pnlIndex);
        FHE.allow(l.pnlIndex, leader);

        for (uint256 i = 0; i < l.followers.length; i++) {
            address who = l.followers[i];
            Follower storage f = _followers[leader][who];
            if (!f.active) continue;
            f.equityIndex = l.pnlIndex;
            FHE.allowThis(f.equityIndex);
            FHE.allow(f.equityIndex, who);
        }
        emit TradeSettled(leader, asset);
    }

    // ------------------------------------------------------------ PnL proof
    /// @notice Close the epoch: reveal ONLY the return bucket + profitable flag.
    ///         Exact index, allocations and positions remain encrypted forever.
    function closeEpoch() external {
        Leader storage l = _leaders[msg.sender];
        if (!l.registered) revert NotLeader();

        euint8 bucket = FHE.asEuint8(0);
        bucket = FHE.select(FHE.ge(l.pnlIndex, FHE.asEuint64(9_000)), FHE.asEuint8(1), bucket);
        bucket = FHE.select(FHE.ge(l.pnlIndex, FHE.asEuint64(BPS)), FHE.asEuint8(2), bucket);
        bucket = FHE.select(FHE.ge(l.pnlIndex, FHE.asEuint64(11_000)), FHE.asEuint8(3), bucket);
        ebool profitable = FHE.ge(l.pnlIndex, FHE.asEuint64(BPS));

        FHE.allowThis(bucket);
        FHE.allowThis(profitable);
        FHE.makePubliclyDecryptable(bucket);
        FHE.makePubliclyDecryptable(profitable);

        _proofs[msg.sender].push(
            EpochProof({
                epoch: l.epoch,
                closedAt: uint64(block.timestamp),
                tradesCopied: l.tradesCopied,
                tradesRefused: l.tradesRefused,
                returnBucket: bucket,
                profitable: profitable
            })
        );
        emit EpochClosed(msg.sender, l.epoch);

        l.epoch += 1;
        l.tradesCopied = 0;
        l.tradesRefused = 0;
        l.pnlIndex = FHE.asEuint64(BPS);
        FHE.allowThis(l.pnlIndex);
        FHE.allow(l.pnlIndex, msg.sender);
    }

    function proofCount(address leader) external view returns (uint256) {
        return _proofs[leader].length;
    }

    /// @notice Handles for offchain decryption (bucket/profitable are publicly decryptable).
    function epochProof(address leader, uint256 i)
        external
        view
        returns (uint64 epoch, uint64 closedAt, uint64 tradesCopied, uint64 tradesRefused, bytes32 bucketHandle, bytes32 profitableHandle)
    {
        EpochProof storage p = _proofs[leader][i];
        return (p.epoch, p.closedAt, p.tradesCopied, p.tradesRefused, euint8.unwrap(p.returnBucket), ebool.unwrap(p.profitable));
    }

    // ------------------------------------------------------- handle getters
    function allocationHandle(address leader, address follower) external view returns (bytes32) {
        return euint64.unwrap(_followers[leader][follower].allocation);
    }

    function positionHandle(address leader, address follower) external view returns (bytes32) {
        return euint64.unwrap(_followers[leader][follower].position);
    }

    function equityIndexHandle(address leader, address follower) external view returns (bytes32) {
        return euint64.unwrap(_followers[leader][follower].equityIndex);
    }

    function pnlIndexHandle(address leader) external view returns (bytes32) {
        return euint64.unwrap(_leaders[leader].pnlIndex);
    }
}
