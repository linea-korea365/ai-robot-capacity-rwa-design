// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20Token {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @title RobotCapacityVault (weETH & Liquid Vault Yield Concept Draft)
/// @notice Models weETH deposits, Liquid Vault share accounting, AI robot capacity tranches,
///         and Robot-to-Robot (R2R) lease yield distribution.
contract RobotCapacityVault {
    struct CapacityTranche {
        address operator;
        bytes32 capabilitySpecHash;
        uint256 totalCapacityUnits;
        uint256 leasedUnits;
        uint256 ratePerUnit; // Settlement amount per unit in vault settlement asset
        uint64 expiry;
        bool active;
    }

    IERC20Token public immutable weEthToken;

    uint256 public nextTrancheId;
    uint256 public totalVaultShares;
    uint256 public totalPrincipalWeEth;
    uint256 public yieldPerShareStored; // Scaled by 1e18

    mapping(uint256 => CapacityTranche) public tranches;
    mapping(address => uint256) public sharesOf;
    mapping(address => uint256) public userYieldPerSharePaid;
    mapping(address => uint256) public pendingYield;

    uint256 private constant PRECISION = 1e18;

    event WeEthDeposited(address indexed depositor, uint256 amount, uint256 sharesMinted);
    event WeEthWithdrawn(address indexed depositor, uint256 amount, uint256 sharesBurned);
    event TrancheRegistered(
        uint256 indexed trancheId,
        address indexed operator,
        bytes32 capabilitySpecHash,
        uint256 totalCapacityUnits,
        uint256 ratePerUnit,
        uint64 expiry
    );
    event CapacityLeasedByRobot(
        uint256 indexed trancheId,
        address indexed lesseeRobot,
        uint256 units,
        uint256 leaseAmount
    );
    event LeaseYieldDistributed(uint256 indexed trancheId, uint256 amount);
    event YieldClaimed(address indexed depositor, uint256 amount);

    error ZeroAddress();
    error InvalidInput();
    error TrancheInactive();
    error InsufficientCapacity();
    error InsufficientShares();
    error TransferFailed();
    error NothingToClaim();

    constructor(address _weEthToken) {
        if (_weEthToken == address(0)) revert ZeroAddress();
        weEthToken = IERC20Token(_weEthToken);
    }

    modifier updateYield(address account) {
        if (account != address(0)) {
            pendingYield[account] += _earned(account);
            userYieldPerSharePaid[account] = yieldPerShareStored;
        }
        _;
    }

    function _earned(address account) internal view returns (uint256) {
        uint256 deltaPerShare = yieldPerShareStored - userYieldPerSharePaid[account];
        return (sharesOf[account] * deltaPerShare) / PRECISION;
    }

    /// @notice Deposit weETH into the Liquid Vault and mint proportional shares.
    /// @dev Caller must approve this contract to spend `amount` of weETH first.
    function depositWeEth(uint256 amount) external updateYield(msg.sender) returns (uint256 sharesMinted) {
        if (amount == 0) revert InvalidInput();

        sharesMinted = (totalVaultShares == 0 || totalPrincipalWeEth == 0)
            ? amount
            : (amount * totalVaultShares) / totalPrincipalWeEth;
        if (sharesMinted == 0) revert InvalidInput();

        sharesOf[msg.sender] += sharesMinted;
        totalVaultShares += sharesMinted;
        totalPrincipalWeEth += amount;

        if (!weEthToken.transferFrom(msg.sender, address(this), amount)) revert TransferFailed();

        emit WeEthDeposited(msg.sender, amount, sharesMinted);
    }

    /// @notice Burn Liquid Vault shares and withdraw weETH principal.
    function withdrawWeEth(uint256 sharesToBurn) external updateYield(msg.sender) returns (uint256 amountOut) {
        if (sharesToBurn == 0) revert InvalidInput();
        if (sharesOf[msg.sender] < sharesToBurn) revert InsufficientShares();

        amountOut = (sharesToBurn * totalPrincipalWeEth) / totalVaultShares;
        if (amountOut == 0) revert InvalidInput();

        sharesOf[msg.sender] -= sharesToBurn;
        totalVaultShares -= sharesToBurn;
        totalPrincipalWeEth -= amountOut;

        if (!weEthToken.transfer(msg.sender, amountOut)) revert TransferFailed();

        emit WeEthWithdrawn(msg.sender, amountOut, sharesToBurn);
    }

    /// @notice Register an AI robot capacity tranche available for Robot-to-Robot leasing.
    function registerCapacityTranche(
        bytes32 capabilitySpecHash,
        uint256 totalCapacityUnits,
        uint256 ratePerUnit,
        uint64 durationSeconds
    ) external returns (uint256 trancheId) {
        if (totalCapacityUnits == 0 || ratePerUnit == 0 || durationSeconds == 0) revert InvalidInput();

        trancheId = ++nextTrancheId;
        uint64 expiryTimestamp = uint64(block.timestamp) + durationSeconds;

        tranches[trancheId] = CapacityTranche({
            operator: msg.sender,
            capabilitySpecHash: capabilitySpecHash,
            totalCapacityUnits: totalCapacityUnits,
            leasedUnits: 0,
            ratePerUnit: ratePerUnit,
            expiry: expiryTimestamp,
            active: true
        });

        emit TrancheRegistered(
            trancheId,
            msg.sender,
            capabilitySpecHash,
            totalCapacityUnits,
            ratePerUnit,
            expiryTimestamp
        );
    }

    /// @notice Robot leases capacity units using weETH and routes yield to Liquid Vault shares.
    function leaseCapacityAndRouteYield(uint256 trancheId, uint256 units) external {
        CapacityTranche storage tranche = tranches[trancheId];
        if (!tranche.active || block.timestamp >= tranche.expiry) revert TrancheInactive();
        if (units == 0 || tranche.leasedUnits + units > tranche.totalCapacityUnits) {
            revert InsufficientCapacity();
        }

        uint256 totalCost = units * tranche.ratePerUnit;
        if (totalCost == 0) revert InvalidInput();

        tranche.leasedUnits += units;

        if (!weEthToken.transferFrom(msg.sender, address(this), totalCost)) revert TransferFailed();

        if (totalVaultShares > 0) {
            yieldPerShareStored += (totalCost * PRECISION) / totalVaultShares;
        }

        emit CapacityLeasedByRobot(trancheId, msg.sender, units, totalCost);
        emit LeaseYieldDistributed(trancheId, totalCost);
    }

    /// @notice Claim accrued R2R capacity yield in weETH.
    function claimYield() external updateYield(msg.sender) returns (uint256 claimed) {
        claimed = pendingYield[msg.sender];
        if (claimed == 0) revert NothingToClaim();

        pendingYield[msg.sender] = 0;

        if (!weEthToken.transfer(msg.sender, claimed)) revert TransferFailed();

        emit YieldClaimed(msg.sender, claimed);
    }

    /// @notice View helper showing total claimable yield for a depositor.
    function claimableYield(address account) external view returns (uint256) {
        return pendingYield[account] + _earned(account);
    }
}
