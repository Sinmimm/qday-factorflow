// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {InvoiceNFT} from "./InvoiceNFT.sol";
import {RiskScorer} from "./RiskScorer.sol";

/// @title FactorMarket — buy invoices at a transparent, on-chain discount.
/// @notice A merchant lists an invoice NFT (escrowed in this contract). Any
///         funder — human or an AI agent — can buy it at the quoted price.
///         The price is computed on-chain at buy time from a PUBLIC formula
///         (see `quote`): base discount + time-to-maturity + payer risk score.
///         The seller receives the price immediately; the NFT (the claim)
///         moves to the funder. There is no protocol fee in v0.
/// @dev Discount formula (basis points, BPS = 10_000):
///      discount = min(3_000, 200 [base 2%] + timeBps + riskBps)
///      timeBps  = min(1_200, (dueDate - now) * 1_200 / 365 days)  // 12% p.a.
///      riskBps  = riskScore (0..1_000_000) * 1_500 / 1_000_000   // up to 15%
///      price    = amount * (10_000 - discount) / 10_000
contract FactorMarket is ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;

    uint256 public constant BPS = 10_000;
    uint256 public constant BASE_BPS = 200; // 2% base discount
    uint256 public constant ANNUAL_BPS = 1_200; // 12% p.a. time component
    uint256 public constant MAX_TIME_BPS = 1_200; // time component cap (12%)
    uint256 public constant MAX_RISK_BPS = 1_500; // risk component cap (15%)
    uint256 public constant MAX_DISCOUNT_BPS = 3_000; // total discount cap (30%)

    IERC20 public immutable token; // tUSD8
    InvoiceNFT public immutable invoiceNft;
    RiskScorer public riskScorer;

    struct Listing {
        address seller;
        uint256 listedAt;
    }

    mapping(uint256 => Listing) public listings;

    event Listed(uint256 indexed tokenId, address indexed seller);
    event Delisted(uint256 indexed tokenId, address indexed seller);
    event Purchased(
        uint256 indexed tokenId,
        address indexed seller,
        address indexed funder,
        uint256 price,
        uint256 discountBps,
        uint256 riskScore
    );
    event RiskScorerSet(address indexed scorer);

    error NotListed(uint256 tokenId);
    error AlreadyListed(uint256 tokenId);
    error NotSeller(address caller);
    error NotInvoiceOwner(address caller);
    error WrongStatus(uint256 tokenId);
    error ZeroAddress();

    constructor(IERC20 token_, InvoiceNFT invoiceNft_, RiskScorer riskScorer_) Ownable(msg.sender) {
        if (address(token_) == address(0) || address(invoiceNft_) == address(0)) revert ZeroAddress();
        token = token_;
        invoiceNft = invoiceNft_;
        riskScorer = riskScorer_;
    }

    function setRiskScorer(RiskScorer scorer_) external onlyOwner {
        riskScorer = scorer_;
        emit RiskScorerSet(address(scorer_));
    }

    /// @notice Transparent discount quote for an invoice. Pure view — anyone
    ///         (including the agent funder) can verify the price off-chain.
    function quote(uint256 tokenId) public view returns (uint256 price, uint256 discountBps, uint256 riskScore) {
        InvoiceNFT.Invoice memory inv = invoiceNft.invoiceOf(tokenId);
        uint256 riskBps = 0;
        if (address(riskScorer) != address(0)) {
            riskScore = riskScorer.score(inv.payer, inv.amount, inv.dueDate);
            riskBps = (riskScore * MAX_RISK_BPS) / riskScorer.scale();
        }
        uint256 timeBps = 0;
        if (inv.dueDate > block.timestamp) {
            timeBps = (uint256(inv.dueDate - block.timestamp) * ANNUAL_BPS) / 365 days;
            if (timeBps > MAX_TIME_BPS) timeBps = MAX_TIME_BPS;
        }
        discountBps = BASE_BPS + timeBps + riskBps;
        if (discountBps > MAX_DISCOUNT_BPS) discountBps = MAX_DISCOUNT_BPS;
        price = (inv.amount * (BPS - discountBps)) / BPS;
    }

    /// @notice Merchant lists an invoice. The NFT is escrowed here until sold or delisted.
    function list(uint256 tokenId) external nonReentrant {
        InvoiceNFT.Invoice memory inv = invoiceNft.invoiceOf(tokenId);
        if (inv.status != InvoiceNFT.Status.Issued) revert WrongStatus(tokenId);
        if (listings[tokenId].seller != address(0)) revert AlreadyListed(tokenId);
        if (invoiceNft.ownerOf(tokenId) != msg.sender) revert NotInvoiceOwner(msg.sender);
        listings[tokenId] = Listing({seller: msg.sender, listedAt: block.timestamp});
        invoiceNft.transferFrom(msg.sender, address(this), tokenId);
        invoiceNft.setStatus(tokenId, InvoiceNFT.Status.Listed);
        emit Listed(tokenId, msg.sender);
    }

    /// @notice Seller takes an unsold listing back.
    function delist(uint256 tokenId) external nonReentrant {
        Listing memory l = listings[tokenId];
        if (l.seller == address(0)) revert NotListed(tokenId);
        if (l.seller != msg.sender) revert NotSeller(msg.sender);
        delete listings[tokenId];
        invoiceNft.setStatus(tokenId, InvoiceNFT.Status.Issued);
        invoiceNft.transferFrom(address(this), msg.sender, tokenId);
        emit Delisted(tokenId, msg.sender);
    }

    /// @notice Funder buys at the CURRENT on-chain quote (recomputed here, so a
    ///         stale off-chain price can never be used). Seller is paid at once.
    function buy(uint256 tokenId) external nonReentrant {
        Listing memory l = listings[tokenId];
        if (l.seller == address(0)) revert NotListed(tokenId);
        (uint256 price, uint256 discountBps, uint256 riskScore) = quote(tokenId);
        delete listings[tokenId];
        token.safeTransferFrom(msg.sender, l.seller, price);
        invoiceNft.setStatus(tokenId, InvoiceNFT.Status.Funded);
        invoiceNft.transferFrom(address(this), msg.sender, tokenId);
        emit Purchased(tokenId, l.seller, msg.sender, price, discountBps, riskScore);
    }
}
