// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts@5.0.0/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts@5.0.0/access/Ownable.sol";

contract PaidNFT is ERC721, Ownable {
    // --- Config / Extensions ---
    uint256 public constant MAX_SUPPLY = 5;  // hard cap
    uint256 public pricePerNFT = 42 ether;       // stored in Wei; set in ETH via setPrice()
    uint256 private _nextTokenId = 1;           // start at 1

    // One fixed metadata JSON URL for all tokens (set once at deploy)
    string public tokenMetadataURL;

    // Events
    event Minted(address indexed minter, uint256 indexed tokenId, string tokenURIValue);
    event Withdraw(address indexed to, uint256 amount);

    constructor(
        string memory name_,
        string memory symbol_,
        string memory fixedMetadataURL  // e.g. your Pinata JSON URL
    )
        ERC721(name_, symbol_)
        Ownable(msg.sender)
    {
        tokenMetadataURL = fixedMetadataURL; // set once; no setter provided
    }


    /// @notice Public mint against fixed price. Builds tokenURI = baseURI + tokenId.
    function mint() external payable returns (uint256 tokenId) {
        // 1) Require correct ETH sent
        require(msg.value >= pricePerNFT, "Incorrect ETH sent"); // msg.value == this.amount

        // 2) Get new tokenId (post-increment pattern)
        tokenId = _nextTokenId++;
        require(tokenId <= MAX_SUPPLY, "Max supply reached");

        
        // 3) Mint to caller
        /* TODO: safe mint to msg.sender with tokenId */
        _safeMint(msg.sender, tokenId);

    }

    /// @notice Owner withdraws all ETH from the contract.
    function withdraw(address payable to) external onlyOwner {
        // 1) Validate destination address - no zero address
        require(to != address(0), "Invalid withdraw address");

        // 2) Read balance
        uint256 bal = address(this).balance;


        // 3) Require positive balance
        require(bal > 0, "No balance to withdraw");

        // 4) Transfer all funds
        to.transfer(bal);

    }/// @notice Same metadata URL for every token (matches your single JSON file)
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        return tokenMetadataURL;
    }

    // Safety nets
    receive() external payable { revert("Use mint()"); }
    fallback() external payable { revert("No fallback"); }
}