// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @notice Minimal subset of the ERC-4337 UserOperation struct for EntryPoint v0.6.
struct UserOperation {
    address sender;
    uint256 nonce;
    bytes initCode;
    bytes callData;
    uint256 callGasLimit;
    uint256 verificationGasLimit;
    uint256 preVerificationGas;
    uint256 maxFeePerGas;
    uint256 maxPriorityFeePerGas;
    bytes paymasterAndData;
    bytes signature;
}

/// @notice Minimal EntryPoint interface bits this paymaster cares about (v0.6).
interface IEntryPoint {
    // ERC-4337 core
    function getUserOpHash(
        UserOperation calldata userOp
    ) external view returns (bytes32);

    // deposit & stake manager surface (v0.6)
    function depositTo(address account) external payable;
    function balanceOf(address account) external view returns (uint256);
    function withdrawTo(
        address payable withdrawAddress,
        uint256 amount
    ) external;

    function addStake(uint32 unstakeDelaySec) external payable;
    function unlockStake() external;
    function withdrawStake(address payable withdrawAddress) external;
}

/// @notice ERC-4337 paymaster interface (v0.6 shape). :contentReference[oaicite:1]{index=1}
interface IPaymaster {
    enum PostOpMode {
        opSucceeded,
        opReverted,
        postOpReverted
    }

    /**
     * @dev Called during validation. Must not modify state in ways that would break simulation.
     * @return context arbitrary data forwarded to _postOp
     * @return validationData packed validation data (0 = valid, 1 = signature failure, etc.)
     */
    function validatePaymasterUserOp(
        UserOperation calldata userOp,
        bytes32 userOpHash,
        uint256 maxCost
    ) external returns (bytes memory context, uint256 validationData);

    /**
     * @dev Called after the UserOperation has been executed.
     */
    function _postOp(
        PostOpMode mode,
        bytes calldata context,
        uint256 actualGasCost
    ) external;
}

/**
 * @title DemoPaymaster
 * @notice Extremely simple ERC-4337 paymaster for EntryPoint v0.6.
 *
 * - Always approves userOps as long as it has some deposit in EntryPoint.
 * - No signatures, no allowlists, no time windows.
 * - For demo/devnet use only.
 */
contract DemoPaymaster is IPaymaster {
    IEntryPoint public immutable entryPoint;
    address public immutable owner;

    modifier onlyOwner() {
        require(msg.sender == owner, "DemoPaymaster: not owner");
        _;
    }

    modifier onlyEntryPoint() {
        require(
            msg.sender == address(entryPoint),
            "DemoPaymaster: only EntryPoint"
        );
        _;
    }

    constructor(IEntryPoint _entryPoint, address _owner) {
        require(
            address(_entryPoint) != address(0),
            "DemoPaymaster: zero EntryPoint"
        );
        require(_owner != address(0), "DemoPaymaster: zero owner");

        entryPoint = _entryPoint;
        owner = _owner;
    }

    /// -----------------------------------------------------------------------
    /// ERC-4337 Paymaster hooks
    /// -----------------------------------------------------------------------

    /**
     * !inheritdoc IPaymaster
     *
     * For demo purposes this:
     *  - requires caller is EntryPoint
     *  - requires this paymaster has a non-zero deposit
     *  - unconditionally approves the userOp (validationData = 0)
     *  - returns empty context (no post-op accounting)
     */
    function validatePaymasterUserOp(
        UserOperation calldata /* userOp */,
        bytes32 /* userOpHash */,
        uint256 /* maxCost */
    )
        external
        view
        onlyEntryPoint
        returns (bytes memory context, uint256 validationData)
    {
        // Simple safety guard: don't sponsor if completely out of deposit.
        uint256 thisDeposit = entryPoint.balanceOf(address(this));
        require(thisDeposit > 0, "DemoPaymaster: no deposit");

        // context = "" (unused), validationData = 0 (valid forever, no aggregator).
        return ("", 0);
    }

    /**
     * !inheritdoc IPaymaster
     *
     * For this demo paymaster, we don't do any post-op accounting.
     */
    function _postOp(
        PostOpMode /* mode */,
        bytes calldata /* context */,
        uint256 /* actualGasCost */
    ) external onlyEntryPoint {
        // no-op
    }

    /// -----------------------------------------------------------------------
    /// Admin helpers for deposit & stake
    /// -----------------------------------------------------------------------

    /// @notice Helper to deposit native token into EntryPoint on behalf of this paymaster.
    ///         This funds gas for sponsored UserOperations.
    function deposit() external payable onlyOwner {
        entryPoint.depositTo{value: msg.value}(address(this));
    }

    /// @notice Withdraws unused deposit from EntryPoint back to the owner.
    function withdrawDeposit(
        address payable to,
        uint256 amount
    ) external onlyOwner {
        entryPoint.withdrawTo(to, amount);
    }

    /// @notice Stake this paymaster in the EntryPoint (required by many bundlers).
    function addStake(uint32 unstakeDelaySec) external payable onlyOwner {
        entryPoint.addStake{value: msg.value}(unstakeDelaySec);
    }

    /// @notice Begin unlock period for staked funds.
    function unlockStake() external onlyOwner {
        entryPoint.unlockStake();
    }

    /// @notice Withdraw staked funds after unlock delay has passed.
    function withdrawStake(address payable to) external onlyOwner {
        entryPoint.withdrawStake(to);
    }
}
