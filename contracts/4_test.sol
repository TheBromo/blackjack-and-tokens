// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

contract Escrow {
    address public buyer;
    address public seller;
    address public arbitrator; // neutral party to resolve disputes
    uint public amount;
    bool public buyerConfirmed;
    bool public sellerDelivered;

    constructor(address _seller, address _arbitrator) payable {
        buyer = msg.sender;          // deployer is buyer
        seller = _seller;
        arbitrator = _arbitrator;
        amount = msg.value;
        buyerConfirmed = false;
        sellerDelivered = false;
    }

    // Seller marks the item as delivered
    function markDelivered() public {
        //Require Statement needed here. Only seller should do it
        require(msg.sender == seller,"Only seller can mark delivered");
        sellerDelivered = true;
    }

    // Buyer confirms delivery
    function confirmReceived() public {
        //Require statements needed. Only buyer can do it and seller must have marked as delivered
        require(msg.sender == buyer && sellerDelivered, "Only buyer can confirm");
        buyerConfirmed = true;
        payable(seller).transfer(amount);
    }

    // Arbitrator resolves disputes
    function resolveDispute(bool releaseToSeller) public {
       // Check msg.sender
       require(msg.sender == arbitrator, "Only arbitrator can resolve dispute");
       
       // If...else statement to pay out to the account chosen by arbitrator
        if (!releaseToSeller) {
            payable(buyer).transfer(amount);
        } else {
            payable(buyer).transfer(amount);

        }
    }
}