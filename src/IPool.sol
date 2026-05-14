//SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;




interface IERC20 {
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
    function transfer(address recipient, uint256 amount) external returns (bool);
}




interface IPool {

    function createPool() external returns (uint256);

    function deposit(uint256 poolId, uint256 amount) external;

    function withdrawDeposit(uint256 poolId) external;

    function cancelPool(uint256 poolId) external;

    function awardPot(uint256 poolId, address winner) external;

    function getBalance(uint256 poolId) external view returns (uint256);


    function updateAdmin(address newAdmin)  external;
}