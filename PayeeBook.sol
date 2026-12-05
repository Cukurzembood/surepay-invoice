// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title PayeeBook — Confirmation-of-Payee registry for SurePay Invoice.
/// @notice QDay's ERC-8004 identity registry is still in internal testing and is
///         NOT open for this challenge (see starter-kit docs, "Confirmation of
///         Payee" track), so SurePay keeps its own minimal name -> address book.
///         A payer UI/CLI resolves a human-readable payee name here BEFORE
///         signing anything, and shows the resolved address to the payer.
/// @dev Self-registration only: an address claims a name for itself. Name
///      uniqueness is first-come-first-served; a name can be released by its
///      owner. This is a demo-grade registry, not a naming service.
contract PayeeBook {
    mapping(bytes32 nameHash => address payee) private _payeeOf;
    mapping(address payee => bytes32 nameHash) private _nameHashOf;
    mapping(bytes32 nameHash => string name) private _nameOf;

    event PayeeRegistered(bytes32 indexed nameHash, string name, address indexed payee);
    event PayeeReleased(bytes32 indexed nameHash, address indexed payee);

    error NameTaken(bytes32 nameHash);
    error NotYourName(bytes32 nameHash);

    /// @notice Claim `name` for msg.sender. One active name per address.
    function register(string calldata name) external {
        bytes32 nameHash = keccak256(bytes(name));
        address current = _payeeOf[nameHash];
        if (current != address(0) && current != msg.sender) revert NameTaken(nameHash);

        // Release the caller's previous name, if any.
        bytes32 old = _nameHashOf[msg.sender];
        if (old != bytes32(0) && old != nameHash) {
            delete _payeeOf[old];
            delete _nameOf[old];
            emit PayeeReleased(old, msg.sender);
        }

        _payeeOf[nameHash] = msg.sender;
        _nameHashOf[msg.sender] = nameHash;
        _nameOf[nameHash] = name;
        emit PayeeRegistered(nameHash, name, msg.sender);
    }

    /// @notice Give up the name currently held by msg.sender.
    function release() external {
        bytes32 nameHash = _nameHashOf[msg.sender];
        if (nameHash == bytes32(0)) revert NotYourName(nameHash);
        delete _payeeOf[nameHash];
        delete _nameOf[nameHash];
        delete _nameHashOf[msg.sender];
        emit PayeeReleased(nameHash, msg.sender);
    }

    /// @notice Resolve a payee name to an address. address(0) = not registered.
    function addressOf(string calldata name) external view returns (address) {
        return _payeeOf[keccak256(bytes(name))];
    }

    /// @notice The name an address currently holds ("" if none).
    function nameOf(address payee) external view returns (string memory) {
        return _nameOf[_nameHashOf[payee]];
    }
}
