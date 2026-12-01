// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {InvoiceNFT} from "./InvoiceNFT.sol";
import {RiskScorer} from "./RiskScorer.sol";

/// @title SettlementRouter — payer settles; funds flow to the CURRENT holder.
/// @notice The payer pays the FULL invoice amount in tUSD8. The money goes to
///         whoever holds the invoice NFT at settlement time — the funder who
///         bought it at a discount, not the original merchant. That is the
///         whole point of factoring: the claim travels with the NFT.
/// @dev Settlement is allowed until dueDate + GRACE_PERIOD (7 days). After the
///      grace period anyone may mark the invoice Defaulted. There is NO refund
///      of the funder's principal on default — the funder took the discount
///      precisely because they bear the payer risk. This is documented honestly
///      in the README (it is not a bug, it is the factoring model).
contract SettlementRouter is ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;

    uint256 public constant GRACE_PERIOD = 7 days;

    IERC20 public immutable token; // tUSD8
    InvoiceNFT public immutable invoiceNft;
    RiskScorer public riskScorer;

    event Settled(uint256 indexed tokenId, address indexed holder, uint256 amount);
    event Defaulted(uint256 indexed tokenId, address indexed payer, uint256 amount);

    error WrongStatus(uint256 tokenId);
    error NotPayer(address caller);
    error SettleWindowClosed(uint256 tokenId);
    error StillInGrace(uint256 tokenId);
    error ZeroAddress();

    constructor(IERC20 token_, InvoiceNFT invoiceNft_, RiskScorer riskScorer_) Ownable(msg.sender) {
        if (address(token_) == address(0) || address(invoiceNft_) == address(0)) revert ZeroAddress();
        token = token_;
        invoiceNft = invoiceNft_;
        riskScorer = riskScorer_;
    }

    /// @notice Payer settles the full amount; it goes to the current NFT holder.
    function settle(uint256 tokenId) external nonReentrant {
        InvoiceNFT.Invoice memory inv = invoiceNft.invoiceOf(tokenId);
        if (inv.status != InvoiceNFT.Status.Funded) revert WrongStatus(tokenId);
        if (msg.sender != inv.payer) revert NotPayer(msg.sender);
        if (block.timestamp > inv.dueDate + GRACE_PERIOD) revert SettleWindowClosed(tokenId);
        address holder = invoiceNft.ownerOf(tokenId);
        token.safeTransferFrom(msg.sender, holder, inv.amount);
        invoiceNft.setStatus(tokenId, InvoiceNFT.Status.Settled);
        if (address(riskScorer) != address(0)) riskScorer.recordOutcome(inv.payer, true);
        emit Settled(tokenId, holder, inv.amount);
    }

    /// @notice Anyone may mark a funded invoice defaulted after due date + grace.
    function markDefaulted(uint256 tokenId) external nonReentrant {
        InvoiceNFT.Invoice memory inv = invoiceNft.invoiceOf(tokenId);
        if (inv.status != InvoiceNFT.Status.Funded) revert WrongStatus(tokenId);
        if (block.timestamp <= inv.dueDate + GRACE_PERIOD) revert StillInGrace(tokenId);
        invoiceNft.setStatus(tokenId, InvoiceNFT.Status.Defaulted);
        if (address(riskScorer) != address(0)) riskScorer.recordOutcome(inv.payer, false);
        emit Defaulted(tokenId, inv.payer, inv.amount);
    }
}
