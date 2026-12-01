// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {RiskScorer} from "./RiskScorer.sol";

/// @title InvoiceNFT — an invoice as a tradable NFT on Aevum.
/// @notice A merchant issues an invoice (amount in tUSD8, payer, due date) and
///         receives an NFT. The NFT IS the claim: whoever holds it when the payer
///         settles receives the full amount via SettlementRouter. Status
///         transitions are performed only by authorized operators (FactorMarket,
///         SettlementRouter). Issuing also feeds the payer's on-chain history in
///         RiskScorer (demo risk score — see that contract).
contract InvoiceNFT is ERC721, Ownable {
    enum Status {
        Issued,
        Listed,
        Funded,
        Settled,
        Defaulted,
        Cancelled
    }

    struct Invoice {
        address merchant;
        address payer;
        uint256 amount; // tUSD8 base units (6 decimals)
        uint64 dueDate;
        uint64 issuedAt;
        Status status;
        string memo; // off-chain reference, e.g. "INV-2026-001"
    }

    uint256 public nextTokenId = 1;
    mapping(uint256 => Invoice) private _invoices;
    mapping(address => bool) public operators;
    RiskScorer public riskScorer;

    event InvoiceIssued(
        uint256 indexed tokenId,
        address indexed merchant,
        address indexed payer,
        uint256 amount,
        uint64 dueDate,
        string memo
    );
    event StatusChanged(uint256 indexed tokenId, Status indexed status);
    event OperatorSet(address indexed operator, bool allowed);
    event RiskScorerSet(address indexed scorer);

    error ZeroAddress();
    error ZeroAmount();
    error DueDateInPast();
    error NotOperator(address caller);
    error InvoiceNotFound(uint256 tokenId);

    constructor() ERC721("FactorFlow Invoice", "FFINV") Ownable(msg.sender) {}

    function setOperator(address operator_, bool allowed) external onlyOwner {
        if (operator_ == address(0)) revert ZeroAddress();
        operators[operator_] = allowed;
        emit OperatorSet(operator_, allowed);
    }

    function setRiskScorer(RiskScorer scorer_) external onlyOwner {
        riskScorer = scorer_;
        emit RiskScorerSet(address(scorer_));
    }

    /// @notice Merchant issues an invoice and mints the claim NFT to themselves.
    function issueInvoice(address payer, uint256 amount, uint64 dueDate, string calldata memo)
        external
        returns (uint256 tokenId)
    {
        if (payer == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (dueDate <= block.timestamp) revert DueDateInPast();
        tokenId = nextTokenId++;
        _invoices[tokenId] = Invoice({
            merchant: msg.sender,
            payer: payer,
            amount: amount,
            dueDate: dueDate,
            issuedAt: uint64(block.timestamp),
            status: Status.Issued,
            memo: memo
        });
        _safeMint(msg.sender, tokenId);
        if (address(riskScorer) != address(0)) {
            riskScorer.recordInvoice(payer, amount);
        }
        emit InvoiceIssued(tokenId, msg.sender, payer, amount, dueDate, memo);
    }

    /// @notice Operator-only status transition (FactorMarket / SettlementRouter).
    function setStatus(uint256 tokenId, Status status) external {
        if (!operators[msg.sender]) revert NotOperator(msg.sender);
        if (_invoices[tokenId].merchant == address(0)) revert InvoiceNotFound(tokenId);
        _invoices[tokenId].status = status;
        emit StatusChanged(tokenId, status);
    }

    function invoiceOf(uint256 tokenId) external view returns (Invoice memory) {
        if (_invoices[tokenId].merchant == address(0)) revert InvoiceNotFound(tokenId);
        return _invoices[tokenId];
    }
}
