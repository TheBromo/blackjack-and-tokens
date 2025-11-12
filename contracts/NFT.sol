// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts@5.0.0/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts@5.0.0/access/Ownable.sol";

contract PaidNFT is ERC721, Ownable {
    // --- Config / Extensions ---
    uint256 public constant MAX_SUPPLY = 1000;  // hard cap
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
        string memory fixedMetadataURL  // e.g. your Pinata JSON URL
    )
        ERC721(name_, symbol_)
        Ownable(msg.sender)
    {
        tokenMetadataURL = fixedMetadataURL; // set once; no setter provided
    }

    /// @notice Set mint price in Ether (e.g., 2 = 2 ETH)
    function setPrice(uint256 newPriceInEther) external onlyOwner {
        require(newPriceInEther > 0, "Price must be > 0");
        pricePerNFT = newPriceInEther * 1 ether;
    }

    /// @notice Mint against current price; enforces MAX_SUPPLY
    function mint() external payable returns (uint256 tokenId) {
        require(msg.value == pricePerNFT, "Wrong ETH sent");
        require(_nextTokenId <= MAX_SUPPLY, "Max supply reached");

        tokenId = _nextTokenId++;
        _safeMint(msg.sender, tokenId);

        emit Minted(msg.sender, tokenId, tokenMetadataURL);
    }

    /// @notice Owner withdraws all ETH
    function withdraw(address payable to) external onlyOwner {
        require(to != address(0), "Zero address");
        uint256 bal = address(this).balance;
        require(bal > 0, "No ETH");
        to.transfer(bal);
        emit Withdraw(to, bal);
    }

    /// @notice Same metadata URL for every token (matches your single JSON file)
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        return tokenMetadataURL;
    }

    // Safety nets
    receive() external payable { revert("Use mint()"); }
    fallback() external payable { revert("No fallback"); }
}
