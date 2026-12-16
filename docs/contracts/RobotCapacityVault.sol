// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title RobotCapacityVault (Concept Draft)
/// @notice Models AI robot capacity RWA tranches, R2R lease settlement, and yield accrual for DeFi vault depositors.
contract RobotCapacityVault {
    struct CapacityTranche {
        address operator;
        bytes32 capabilitySpecHash;
        uint256 totalCapacityUnits;
        uint256 leasedUnits;
        uint256 ratePerUnit;
        uint64 expiry;
        bool active;
    }

    uint256 public nextTrancheId;
    uint256 public totalVaultShares;
    uint256 public totalAccruedYield;

    mapping(uint256 => CapacityTranche) public tranches;
    mapping(address => uint256) public depositorShares;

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
        uint256 paidAmount
    );
    event LiquidityDeposited(address indexed depositor, uint256 amount, uint256 sharesMinted);
    event YieldClaimed(address indexed depositor, uint256 yieldAmount);

    error InvalidInput();
    error TrancheInactive();
    error InsufficientCapacity();
    error NothingToClaim();

    /// @notice DeFi participants (e.g., ethFi vault layer) deposit ETH liquidity to back robot capacity tranches.
    function depositLiquidity() external payable {
        if (msg.value == 0) revert InvalidInput();
        depositorShares[msg.sender] += msg.value;
        totalVaultShares += msg.value;
        emit LiquidityDeposited(msg.sender, msg.value, msg.value);
    }

    /// @notice Registers a Plume-verified robot capacity RWA tranche for R2R leasing on Linea.
    function registerCapacityTranche(
        bytes32 capabilitySpecHash,
        uint256 totalCapacityUnits,
        uint256 ratePerUnit,
        uint64 durationSeconds
    ) external returns (uint256 trancheId) {
        if (totalCapacityUnits == 0 || ratePerUnit == 0 || durationSeconds == 0) revert InvalidInput();

        trancheId = ++nextTrancheId;
        tranches[trancheId] = CapacityTranche({
            operator: msg.sender,
            capabilitySpecHash: capabilitySpecHash,
            totalCapacityUnits: totalCapacityUnits,
            leasedUnits: 0,
            ratePerUnit: ratePerUnit,
            expiry: uint64(block.timestamp) + durationSeconds,
            active: true
        });

        emit TrancheRegistered(
            trancheId,
            msg.sender,
            capabilitySpecHash,
            totalCapacityUnits,
            ratePerUnit,
            uint64(block.timestamp) + durationSeconds
        );
    }

    /// @notice Robot-to-Robot (R2R) lease execution settling capacity usage into the vault yield pool.
    function leaseCapacity(uint256 trancheId, uint256 units) external payable {
        CapacityTranche storage tranche = tranches[trancheId];
        if (!tranche.active || block.timestamp >= tranche.expiry) revert TrancheInactive();
        if (units == 0 || tranche.leasedUnits + units > tranche.totalCapacityUnits) {
            revert InsufficientCapacity();
        }

        uint256 cost = units * tranche.ratePerUnit;
        if (msg.value != cost) revert InvalidInput();

        tranche.leasedUnits += units;
        totalAccruedYield += cost;

        emit CapacityLeasedByRobot(trancheId, msg.sender, units, cost);
    }

    /// @notice Allows DeFi vault depositors to claim their proportional R2R yield share.
    function claimProportionalYield() external {
        uint256 shares = depositorShares[msg.sender];
        if (shares == 0 || totalVaultShares == 0 || totalAccruedYield == 0) revert NothingToClaim();

        uint256 payout = (totalAccruedYield * shares) / totalVaultShares;
        if (payout == 0) revert NothingToClaim();

        totalAccruedYield -= payout;
        (bool ok, ) = payable(msg.sender).call{value: payout}("");
        if (!ok) revert InvalidInput();

        emit YieldClaimed(msg.sender, payout);
    }
}
