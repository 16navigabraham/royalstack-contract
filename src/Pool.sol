//SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./IPool.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";



contract Pool is IPool, ReentrancyGuard {

    struct PoolData {
        uint256 id;
        address creator;
        status poolStatus;
        address[5] participants;
         uint256 participantCount;
        uint256 totalDeposited;
        mapping(address => uint256) userBalances;
    } 

enum status {
      CLOSED,
      ACTIVE
    }   

//mapping of pool id to pool details
mapping(uint256 => PoolData) public pools;
//pool counts
uint256 public poolCount;





//Admin create pool event 
event PoolCreated(uint256 indexed poolId, address indexed creator);

//Participants deposit event
event DepositMade(uint256 indexed poolId, address indexed participant, uint256 amount);

//Participants withdraw event
event WithdrawalMade(uint256 indexed poolId, address indexed participant, uint256 amount);

//reward distribution event
event awardedPot(uint256 indexed poolId, address indexed participant, uint256 amount);

//CANCELL THE POOL
event PoolCancelled(uint256 indexed poolId, address indexed creator);

//upadte admin
event AdminUpdated(address indexed oldAdmin, address indexed newAdmin);


//admin address
address public Admin;
//treasury address
address public treasury;
//mezo token address
IERC20 public immutable mezoToken;


constructor(address _admin, address _mezoToken, address _treasury) {
    require(_admin != address(0), "Invalid admin");
    require(_mezoToken != address(0), "Invalid token");
    require(_treasury != address(0), "Invalid treasury");
    Admin = _admin;
    mezoToken = IERC20(_mezoToken);
    treasury = _treasury;
}
  

modifier onlyAdmin() {
    require(msg.sender == Admin, "Only admin can perform this action");
    _;
}




function createPool() external onlyAdmin   override returns (uint256) {
    poolCount++;
    PoolData storage newPool = pools[poolCount];
    newPool.id = poolCount;
    newPool.creator = msg.sender;
    newPool.poolStatus = status.ACTIVE;
    newPool.participantCount = 0;
    emit PoolCreated(poolCount, msg.sender);
    return poolCount;

}


function deposit(uint256 poolId, uint256 amount) external nonReentrant  override {
    PoolData storage p = pools[poolId];
    require(p.creator != address(0), "Pool does not exist");
    require(amount > 0, "Amount must be greater than 0");
    require(p.poolStatus == status.ACTIVE, "Pool is not active");

  if (p.userBalances[msg.sender] == 0) {
         require(p.participantCount < 5, "Pool participant limit exceeded");
        p.participants[p.participantCount] = msg.sender;
        p.participantCount++;
    }

    p.userBalances[msg.sender] += amount;
    p.totalDeposited += amount;
   

    bool success = mezoToken.transferFrom(msg.sender, address(this), amount);
    require(success, "Transfer failed");

    emit DepositMade(poolId, msg.sender, amount);

    }

function withdrawDeposit(uint256 poolId) external nonReentrant {
  PoolData storage pool = pools[poolId];
  require(pool.creator != address(0), "Pool does not exist");
  require(pool.poolStatus == status.ACTIVE, "Pool is not active");
  require(pool.userBalances[msg.sender] > 0, "No deposit");
  
  uint256 amount = pool.userBalances[msg.sender];
  pool.userBalances[msg.sender] = 0;
  pool.totalDeposited -= amount;

  // find and remove participant from array
for (uint256 i = 0; i < pool.participantCount; i++) {
    if (pool.participants[i] == msg.sender) {
        pool.participants[i] = pool.participants[pool.participantCount - 1];
        pool.participants[pool.participantCount - 1] = address(0);
        pool.participantCount--;
        break;
    }
}

  bool success = mezoToken.transfer(msg.sender, amount);
  require(success, "Transfer failed");
  
  emit WithdrawalMade(poolId, msg.sender, amount);
}



function awardPot(uint256 poolId, address winner) external onlyAdmin nonReentrant override {
    PoolData storage p = pools[poolId];
    require(p.creator != address(0), "Pool does not exist");
    require(p.poolStatus == status.ACTIVE, "Pool is not active");
    uint256 pot = p.totalDeposited;
    require(pot > 0, "Empty pool");

    bool isParticipant = false;
    for (uint256 i = 0; i < p.participantCount; i++) {
        if (p.participants[i] == winner) {
            isParticipant = true;
        }
        p.userBalances[p.participants[i]] = 0;
    }
    require(isParticipant, "Winner is not a participant");
    p.totalDeposited = 0;
    p.poolStatus = status.CLOSED;

    uint256 fee       = pot / 10;
    uint256 netReward = pot - fee;

    bool s1 = mezoToken.transfer(winner, netReward);
    require(s1, "Reward transfer failed");
    bool s2 = mezoToken.transfer(treasury, fee);
    require(s2, "Fee transfer failed");

    emit awardedPot(poolId, winner, netReward);
}


function cancelPool(uint256 poolId) external onlyAdmin nonReentrant  override{
    PoolData storage pool = pools[poolId];
    require(pool.creator != address(0), "Pool does not exist");
    require(pool.poolStatus == status.ACTIVE, "Pool is not active");
    pool.poolStatus = status.CLOSED;
    // Refund participants
    for (uint256 i = 0; i < pool.participantCount; i++) {
        address participant = pool.participants[i];
        // Implementation for refunding 
        uint256 refund = pool.userBalances[participant];
            if (refund > 0) {
                pool.userBalances[participant] = 0;
            bool success = mezoToken.transfer(participant, refund);
            require(success, "Transfer failed");
             pool.totalDeposited -= refund;
}
    }
         emit PoolCancelled(poolId, pool.creator);

}



    function getBalance(uint256 poolId) public override view returns (uint256) {
        PoolData storage pool = pools[poolId];
        return pool.totalDeposited;
    }


    function getUserBalance(uint256 poolId, address user) external view returns (uint256) {
    return pools[poolId].userBalances[user];
}




    function updateAdmin(address newAdmin) external onlyAdmin override {
        require(newAdmin != address(0), "Invalid address");
    // Implementation for updating the admin address
   address oldAdmin = Admin;
    Admin = newAdmin;
    emit AdminUpdated(oldAdmin, newAdmin);

    }

 


}