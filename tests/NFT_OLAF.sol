// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts@5.0.0/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts@5.0.0/access/Ownable.sol";

contract PaidNFT is ERC721, Ownable {
    // --- Config / Extensions ---
    uint256 public constant MAX_SUPPLY = 10000;  // hard cap
    uint256 public pricePerNFT = 1 ether;       // stored in Wei; set in ETH via setPrice()
    uint256 private _nextTokenId = 1;           // start at 1

    // One fixed metadata JSON URL for all tokens (set once at deploy)
    string public tokenMetadataURL;

    // Events
    event Minted(address indexed minter, uint256 indexed tokenId, string tokenURIValue);
    event Withdraw(address indexed to, uint256 amount);

    constructor(
        string memory name_,
        string memory symbol_,
        string memory fixedMetadataURL,  // e.g. your Pinata JSON URL
        uint256 price_
    )
        ERC721(name_, symbol_)
        Ownable(msg.sender)
        
    {
        pricePerNFT = price_ * 1 ether;
        tokenMetadataURL = fixedMetadataURL; // set once; no setter provided
    }


    /// @notice Public mint against fixed price. Builds tokenURI = baseURI + tokenId.
    function mint() external payable returns (uint256 tokenId) {
        // 1) Require correct ETH sent
        require(msg.value >= pricePerNFT, "Incorrect ETH sent");

        // Only mint if still available 
        require(_nextTokenId <= MAX_SUPPLY, "Sold out");

        // 2) Get new tokenId (post-increment pattern)
        tokenId = _nextTokenId++;

        // 3) Mint to caller
        /* TODO: safe mint to msg.sender with tokenId */
        _safeMint(msg.sender, tokenId);

        emit Minted(msg.sender, tokenId, tokenMetadataURL);
    }

    /// @notice Owner withdraws all ETH from the contract.
    function withdraw(address payable to) external onlyOwner {
        // 1) Validate destination address - no zero address
        require(to != address(0), "Address 0");

        // 2) Read balance
        uint256 bal = address(this).balance;


        // 3) Require positive balance
        require(bal > 0, "No funds");

        // 4) Transfer all funds
        to.transfer(bal);

        emit Withdraw(msg.sender, bal);

    }/// @notice Same metadata URL for every token (matches your single JSON file)
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        return tokenMetadataURL;
    }

    function setPrice(uint256 newPriceInEther) external onlyOwner{
        require(newPriceInEther > 0, "Price must be greater than 0");
        pricePerNFT = newPriceInEther * 1 ether;
    }

    // Safety nets
    receive() external payable { revert("Use mint()"); }
    fallback() external payable { revert("No fallback"); }
}
