// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

/// @title HauntedChainV2 — RPG demo w/ level-based abilities, shop, points
/// @notice Demo contract for Somnia testnet. Uses pseudo-randomness: NOT for production RNG.
contract HauntedChainV2 {
    address public owner;
    uint public totalPlayers;

    // Abilities ids
    uint8 public constant AB_GHOST_SENSE = 1;    // +bonus points on play
    uint8 public constant AB_SHADOW_STEP = 2;    // chance to dodge death
    uint8 public constant AB_FEAR_BURST  = 3;    // double points for a round (cooldown)
    uint8 public constant AB_ASCENDED    = 4;    // grants immortalRounds when reached

    struct Player {
        uint256 level;
        bool alive;
        bool joined;
        uint256 points;        // accumulated points
        uint256 gold;          // wei received from purchases (demo)
        uint256 immortalRounds; // number of rounds player cannot die
        mapping(uint8 => uint256) abilityCooldown; // abilityId -> last used timestamp
        mapping(uint8 => bool) unlocked; // ability unlocked flags
    }

    // Weapon store
    mapping(uint256 => uint256) public weaponPriceWei; // weaponId => price
    mapping(address => mapping(uint256 => bool)) public ownsWeapon;

    // Player storage (use internal mapping to support nested maps)
    mapping(address => Player) internal _players;

    // Events
    event PlayerJoined(address indexed player);
    event PlayerAdvanced(address indexed player, uint256 newLevel);
    event PlayerDied(address indexed player);
    event PointsEarned(address indexed player, uint256 pointsGained, uint256 totalPoints);
    event WeaponPurchased(address indexed player, uint256 weaponId, uint256 priceWei);
    event AbilityUnlocked(address indexed player, uint8 abilityId);
    event AbilityUsed(address indexed player, uint8 abilityId);

    modifier onlyOwner() {
        require(msg.sender == owner, "only owner");
        _;
    }

    constructor() {
        owner = msg.sender;
        // default weapon prices for demo (adjustable)
        weaponPriceWei[1] = 0.01 ether;
        weaponPriceWei[2] = 0.02 ether;
        weaponPriceWei[3] = 0.05 ether;
    }

    // ---------- Player helpers ----------
    function _player(address who) internal view returns (Player storage) {
        return _players[who];
    }

    /// @notice Register the sender as a player
    function joinGame() external {
        Player storage p = _players[msg.sender];
        require(!p.joined, "already joined");
        p.joined = true;
        p.alive = true;
        p.level = 1;
        p.points = 0;
        p.gold = 0;
        p.immortalRounds = 0;
        totalPlayers += 1;

        // no abilities unlocked at level 1
        emit PlayerJoined(msg.sender);
    }

    /// @notice Play a round: award 1..10 points, small chance to die (unless immortal or dodge)
    /// @dev Uses pseudo-random seed - DEMO only
    function playRound() external {
        Player storage p = _players[msg.sender];
        require(p.joined, "not joined");
        require(p.alive || p.immortalRounds > 0, "player dead");

        // pseudo random seed demo
        uint256 seed = uint256(keccak256(abi.encodePacked(block.timestamp, msg.sender, block.difficulty)));
        uint256 points = (seed % 10) + 1; // 1..10 base

        // apply GhostSense: +2 points bonus if unlocked
        if (p.unlocked[AB_GHOST_SENSE]) {
            points += 2;
        }

        // apply FearBurst (double points) if unlocked and not on cooldown
        if (p.unlocked[AB_FEAR_BURST]) {
            // simple cooldown: 60 seconds per use for demo
            uint256 last = p.abilityCooldown[AB_FEAR_BURST];
            if (block.timestamp >= last + 60) {
                points = points * 2;
                p.abilityCooldown[AB_FEAR_BURST] = block.timestamp;
                emit AbilityUsed(msg.sender, AB_FEAR_BURST);
            }
        }

        p.points += points;
        emit PointsEarned(msg.sender, points, p.points);

        // immortal rounds consumption
        if (p.immortalRounds > 0) {
            p.immortalRounds -= 1; // consume one immortal round — safe for that round
            return; // cannot die this round
        }

        // death chance (6% base)
        uint256 deathRoll = seed % 100;
        bool died = false;

        // ShadowStep: dodge chance ~20% if unlocked (demo)
        if (p.unlocked[AB_SHADOW_STEP]) {
            if ((seed >> 8) % 100 < 20) {
                // dodge — no death
            } else {
                if (deathRoll < 6) died = true;
            }
        } else {
            if (deathRoll < 6) died = true;
        }

        if (died) {
            p.alive = false;
            emit PlayerDied(msg.sender);
        }
    }

    /// @notice Attempt to advance to the next level (must be joined and alive)
    /// @dev Also unlocks abilities at certain milestones
    function tryNextLevel() external {
        Player storage p = _players[msg.sender];
        require(p.joined, "not joined");
        require(p.alive || p.immortalRounds > 0, "dead cannot advance");

        p.level += 1;

        // unlock abilities at milestones
        if (p.level == 5 && !p.unlocked[AB_GHOST_SENSE]) {
            p.unlocked[AB_GHOST_SENSE] = true;
            emit AbilityUnlocked(msg.sender, AB_GHOST_SENSE);
        }
        if (p.level == 10 && !p.unlocked[AB_SHADOW_STEP]) {
            p.unlocked[AB_SHADOW_STEP] = true;
            emit AbilityUnlocked(msg.sender, AB_SHADOW_STEP);
        }
        if (p.level == 15 && !p.unlocked[AB_FEAR_BURST]) {
            p.unlocked[AB_FEAR_BURST] = true;
            emit AbilityUnlocked(msg.sender, AB_FEAR_BURST);
        }
        if (p.level == 20 && !p.unlocked[AB_ASCENDED]) {
            p.unlocked[AB_ASCENDED] = true;
            // grant immortalRounds as reward (e.g., 5 immortal rounds)
            p.immortalRounds = p.immortalRounds + 5;
            emit AbilityUnlocked(msg.sender, AB_ASCENDED);
        }

        emit PlayerAdvanced(msg.sender, p.level);
    }

    /// @notice Buy weapon with native token (payable). Overpay is refunded.
    function buyWeapon(uint256 weaponId) external payable {
        Player storage p = _players[msg.sender];
        require(p.joined, "not joined");
        require(p.alive || p.immortalRounds > 0, "dead cannot buy");

        uint256 price = weaponPriceWei[weaponId];
        require(price > 0, "weapon not sold");
        require(msg.value >= price, "insufficient payment");

        // mark ownership
        ownsWeapon[msg.sender][weaponId] = true;

        // accumulate paid amount into player's gold (demo)
        p.gold += price;

        // refund extra
        if (msg.value > price) {
            uint256 change = msg.value - price;
            (bool s, ) = payable(msg.sender).call{value: change}("");
            require(s, "refund failed");
        }

        emit WeaponPurchased(msg.sender, weaponId, price);
    }

    /// @notice Owner: set weapon price
    function setWeaponPrice(uint256 weaponId, uint256 priceWei) external onlyOwner {
        weaponPriceWei[weaponId] = priceWei;
    }

    /// @notice Owner withdraw contract balance
    function withdraw(address payable to) external onlyOwner {
        uint256 bal = address(this).balance;
        require(bal > 0, "no balance");
        (bool s, ) = to.call{value: bal}("");
        require(s, "withdraw failed");
    }

    /// @notice Return player tuple: level, alive, joined, points, gold, immortalRounds
    function getPlayer(address _player) external view returns (
        uint256 level,
        bool alive,
        bool joined,
        uint256 points,
        uint256 gold,
        uint256 immortalRounds
    ) {
        Player storage p = _players[_player];
        return (p.level, p.alive, p.joined, p.points, p.gold, p.immortalRounds);
    }

    /// @notice Helper: check if player owns weapon
    function hasWeapon(address player, uint256 weaponId) external view returns (bool) {
        return ownsWeapon[player][weaponId];
    }

    // Accept native token
    receive() external payable {}
}

