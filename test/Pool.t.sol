// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/Pool.sol";

contract MockERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(balanceOf[from] >= amount, "Insufficient balance");
        require(allowance[from][msg.sender] >= amount, "Insufficient allowance");
        balanceOf[from] -= amount;
        allowance[from][msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "Insufficient balance");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

contract PoolTest is Test {
    Pool pool;
    MockERC20 token;

    address admin    = makeAddr("admin");
    address treasury = makeAddr("treasury");
    address alice    = makeAddr("alice");
    address bob      = makeAddr("bob");
    address carol    = makeAddr("carol");
    address dave     = makeAddr("dave");
    address eve      = makeAddr("eve");
    address frank    = makeAddr("frank");

    uint256 constant DEPOSIT = 100e18;

    event PoolCreated(uint256 indexed poolId, address indexed creator);
    event DepositMade(uint256 indexed poolId, address indexed participant, uint256 amount);
    event awardedPot(uint256 indexed poolId, address indexed participant, uint256 amount);
    event PoolCancelled(uint256 indexed poolId, address indexed creator);
    event AdminUpdated(address indexed oldAdmin, address indexed newAdmin);
    event WithdrawalMade(uint256 indexed poolId, address indexed participant, uint256 amount);

    function setUp() public {
        token = new MockERC20();
        vm.prank(admin);
        pool = new Pool(admin, address(token), treasury);

        token.mint(alice, 1000e18);
        token.mint(bob,   1000e18);
        token.mint(carol, 1000e18);
        token.mint(dave,  1000e18);
        token.mint(eve,   1000e18);
        token.mint(frank, 1000e18);
    }

    // ── helpers ──────────────────────────────────────────────────────────────

    function _createPool() internal returns (uint256 poolId) {
        vm.prank(admin);
        poolId = pool.createPool();
    }

    function _deposit(address user, uint256 poolId, uint256 amount) internal {
        vm.prank(user);
        token.approve(address(pool), amount);
        vm.prank(user);
        pool.deposit(poolId, amount);
    }

    // ── constructor ──────────────────────────────────────────────────────────

    function test_constructor_setsAdmin() public view {
        assertEq(pool.Admin(), admin);
    }

    function test_constructor_setsTreasury() public view {
        assertEq(pool.treasury(), treasury);
    }

    function test_constructor_setsMezoToken() public view {
        assertEq(address(pool.mezoToken()), address(token));
    }

    function test_constructor_revertsOnZeroAdmin() public {
        vm.expectRevert("Invalid admin");
        new Pool(address(0), address(token), treasury);
    }

    function test_constructor_revertsOnZeroToken() public {
        vm.expectRevert("Invalid token");
        new Pool(admin, address(0), treasury);
    }

    function test_constructor_revertsOnZeroTreasury() public {
        vm.expectRevert("Invalid treasury");
        new Pool(admin, address(token), address(0));
    }

    // ── createPool ───────────────────────────────────────────────────────────

    function test_createPool_incrementsPoolCount() public {
        assertEq(pool.poolCount(), 0);
        _createPool();
        assertEq(pool.poolCount(), 1);
    }

    function test_createPool_returnsCorrectId() public {
        uint256 id = _createPool();
        assertEq(id, 1);
    }

    function test_createPool_multiplePoolsHaveUniqueIds() public {
        uint256 id1 = _createPool();
        uint256 id2 = _createPool();
        assertEq(id1, 1);
        assertEq(id2, 2);
    }

    function test_createPool_emitsEvent() public {
        vm.expectEmit(true, true, false, false);
        emit PoolCreated(1, admin);
        vm.prank(admin);
        pool.createPool();
    }

    function test_createPool_revertsIfNotAdmin() public {
        vm.prank(alice);
        vm.expectRevert("Only admin can perform this action");
        pool.createPool();
    }

    // ── deposit ──────────────────────────────────────────────────────────────

    function test_deposit_updatesUserBalance() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        assertEq(pool.getUserBalance(poolId, alice), DEPOSIT);
    }

    function test_deposit_updatesTotalDeposited() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        assertEq(pool.getBalance(poolId), DEPOSIT);
    }

    function test_deposit_transfersTokensToContract() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        assertEq(token.balanceOf(address(pool)), DEPOSIT);
    }

    function test_deposit_multipleUsersAccumulate() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);
        assertEq(pool.getBalance(poolId), DEPOSIT * 2);
    }

    function test_deposit_emitsEvent() public {
        uint256 poolId = _createPool();
        vm.prank(alice);
        token.approve(address(pool), DEPOSIT);
        vm.expectEmit(true, true, false, true);
        emit DepositMade(poolId, alice, DEPOSIT);
        vm.prank(alice);
        pool.deposit(poolId, DEPOSIT);
    }

    function test_deposit_revertsOnZeroAmount() public {
        uint256 poolId = _createPool();
        vm.prank(alice);
        vm.expectRevert("Amount must be greater than 0");
        pool.deposit(poolId, 0);
    }

    function test_deposit_revertsIfPoolDoesNotExist() public {
        vm.prank(alice);
        token.approve(address(pool), DEPOSIT);
        vm.prank(alice);
        vm.expectRevert("Pool does not exist");
        pool.deposit(999, DEPOSIT);
    }

    function test_deposit_revertsIfPoolClosed() public {
        uint256 poolId = _createPool();
        vm.prank(admin);
        pool.cancelPool(poolId);

        vm.prank(alice);
        token.approve(address(pool), DEPOSIT);
        vm.prank(alice);
        vm.expectRevert("Pool is not active");
        pool.deposit(poolId, DEPOSIT);
    }

    function test_deposit_revertsWhenParticipantLimitReached() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);
        _deposit(carol, poolId, DEPOSIT);
        _deposit(dave,  poolId, DEPOSIT);
        _deposit(eve,   poolId, DEPOSIT);

        vm.prank(frank);
        token.approve(address(pool), DEPOSIT);
        vm.prank(frank);
        vm.expectRevert("Pool participant limit exceeded");
        pool.deposit(poolId, DEPOSIT);
    }

    function test_deposit_existingParticipantCanTopUpWhenFull() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);
        _deposit(carol, poolId, DEPOSIT);
        _deposit(dave,  poolId, DEPOSIT);
        _deposit(eve,   poolId, DEPOSIT);

        _deposit(alice, poolId, DEPOSIT);
        assertEq(pool.getUserBalance(poolId, alice), DEPOSIT * 2);
    }

    function test_deposit_existingParticipantDoesNotIncreaseCount() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(alice, poolId, DEPOSIT);

        (,,, uint256 count,) = pool.pools(poolId);
        assertEq(count, 1);
    }

    // ── awardPot ─────────────────────────────────────────────────────────────

    function test_awardPot_winnerReceivesEntirePotMinusFee() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, 100e18);
        _deposit(bob,   poolId, 100e18);
        _deposit(carol, poolId, 100e18);

        uint256 before = token.balanceOf(alice);
        vm.prank(admin);
        pool.awardPot(poolId, alice);

        // pot = 300e18, fee = 30e18, net = 270e18
        assertEq(token.balanceOf(alice), before + 270e18);
    }

    function test_awardPot_feeIsOnTotalPotNotJustWinnersDeposit() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, 100e18);
        _deposit(bob,   poolId, 200e18);

        uint256 treasuryBefore = token.balanceOf(treasury);
        vm.prank(admin);
        pool.awardPot(poolId, alice);

        // pot = 300e18, fee = 30e18
        assertEq(token.balanceOf(treasury), treasuryBefore + 30e18);
    }

    function test_awardPot_zeroesAllParticipantBalances() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);
        vm.prank(admin);
        pool.awardPot(poolId, alice);

        assertEq(pool.getUserBalance(poolId, alice), 0);
        assertEq(pool.getUserBalance(poolId, bob),   0);
    }

    function test_awardPot_zeroesTotalDeposited() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);
        vm.prank(admin);
        pool.awardPot(poolId, alice);

        assertEq(pool.getBalance(poolId), 0);
    }

    function test_awardPot_closesPoolAfterAwarding() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        vm.prank(admin);
        pool.awardPot(poolId, alice);

        vm.prank(bob);
        token.approve(address(pool), DEPOSIT);
        vm.prank(bob);
        vm.expectRevert("Pool is not active");
        pool.deposit(poolId, DEPOSIT);
    }

    function test_awardPot_emitsEvent() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, 100e18);

        vm.expectEmit(true, true, false, true);
        emit awardedPot(poolId, alice, 90e18);
        vm.prank(admin);
        pool.awardPot(poolId, alice);
    }

    function test_awardPot_revertsIfNotAdmin() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        vm.prank(alice);
        vm.expectRevert("Only admin can perform this action");
        pool.awardPot(poolId, alice);
    }

    function test_awardPot_revertsIfPoolDoesNotExist() public {
        vm.prank(admin);
        vm.expectRevert("Pool does not exist");
        pool.awardPot(999, alice);
    }

    function test_awardPot_revertsIfPoolClosed() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        vm.prank(admin);
        pool.cancelPool(poolId);

        vm.prank(admin);
        vm.expectRevert("Pool is not active");
        pool.awardPot(poolId, alice);
    }

    function test_awardPot_revertsIfEmptyPool() public {
        uint256 poolId = _createPool();
        vm.prank(admin);
        vm.expectRevert("Empty pool");
        pool.awardPot(poolId, alice);
    }

    function test_awardPot_cannotAwardTwice() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        vm.prank(admin);
        pool.awardPot(poolId, alice);

        vm.prank(admin);
        vm.expectRevert("Pool is not active");
        pool.awardPot(poolId, alice);
    }

    function test_awardPot_revertsIfWinnerNotParticipant() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);

        vm.prank(admin);
        vm.expectRevert("Winner is not a participant");
        pool.awardPot(poolId, carol);
    }

    // ── cancelPool ───────────────────────────────────────────────────────────

    function test_cancelPool_closesPool() public {
        uint256 poolId = _createPool();
        vm.prank(admin);
        pool.cancelPool(poolId);

        vm.prank(alice);
        token.approve(address(pool), DEPOSIT);
        vm.prank(alice);
        vm.expectRevert("Pool is not active");
        pool.deposit(poolId, DEPOSIT);
    }

    function test_cancelPool_refundsAllParticipants() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);

        uint256 aliceBefore = token.balanceOf(alice);
        uint256 bobBefore   = token.balanceOf(bob);

        vm.prank(admin);
        pool.cancelPool(poolId);

        assertEq(token.balanceOf(alice), aliceBefore + DEPOSIT);
        assertEq(token.balanceOf(bob),   bobBefore   + DEPOSIT);
    }

    function test_cancelPool_zeroesTotalDeposited() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);

        vm.prank(admin);
        pool.cancelPool(poolId);

        assertEq(pool.getBalance(poolId), 0);
    }

    function test_cancelPool_zeroesIndividualBalances() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);

        vm.prank(admin);
        pool.cancelPool(poolId);

        assertEq(pool.getUserBalance(poolId, alice), 0);
    }

    function test_cancelPool_emitsEvent() public {
        uint256 poolId = _createPool();
        vm.expectEmit(true, true, false, false);
        emit PoolCancelled(poolId, admin);
        vm.prank(admin);
        pool.cancelPool(poolId);
    }

    function test_cancelPool_revertsIfNotAdmin() public {
        uint256 poolId = _createPool();
        vm.prank(alice);
        vm.expectRevert("Only admin can perform this action");
        pool.cancelPool(poolId);
    }

    function test_cancelPool_revertsIfPoolDoesNotExist() public {
        vm.prank(admin);
        vm.expectRevert("Pool does not exist");
        pool.cancelPool(999);
    }

    function test_cancelPool_revertsIfAlreadyClosed() public {
        uint256 poolId = _createPool();
        vm.prank(admin);
        pool.cancelPool(poolId);

        vm.prank(admin);
        vm.expectRevert("Pool is not active");
        pool.cancelPool(poolId);
    }

    function test_cancelPool_withNoParticipantsSucceeds() public {
        uint256 poolId = _createPool();
        vm.prank(admin);
        pool.cancelPool(poolId);
        assertEq(pool.getBalance(poolId), 0);
    }

    // ── updateAdmin ──────────────────────────────────────────────────────────

    function test_updateAdmin_setsNewAdmin() public {
        vm.prank(admin);
        pool.updateAdmin(alice);
        assertEq(pool.Admin(), alice);
    }

    function test_updateAdmin_emitsEvent() public {
        vm.expectEmit(true, true, false, false);
        emit AdminUpdated(admin, alice);
        vm.prank(admin);
        pool.updateAdmin(alice);
    }

    function test_updateAdmin_oldAdminLosesAccess() public {
        vm.prank(admin);
        pool.updateAdmin(alice);

        vm.prank(admin);
        vm.expectRevert("Only admin can perform this action");
        pool.createPool();
    }

    function test_updateAdmin_newAdminCanCreatePool() public {
        vm.prank(admin);
        pool.updateAdmin(alice);

        vm.prank(alice);
        uint256 id = pool.createPool();
        assertEq(id, 1);
    }

    function test_updateAdmin_revertsIfNotAdmin() public {
        vm.prank(alice);
        vm.expectRevert("Only admin can perform this action");
        pool.updateAdmin(alice);
    }

    function test_updateAdmin_revertsOnZeroAddress() public {
        vm.prank(admin);
        vm.expectRevert("Invalid address");
        pool.updateAdmin(address(0));
    }

    // ── withdrawDeposit ──────────────────────────────────────────────────────

    function test_withdrawDeposit_returnsTokensToUser() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);

        uint256 before = token.balanceOf(alice);
        vm.prank(alice);
        pool.withdrawDeposit(poolId);

        assertEq(token.balanceOf(alice), before + DEPOSIT);
    }

    function test_withdrawDeposit_zeroesUserBalance() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);

        vm.prank(alice);
        pool.withdrawDeposit(poolId);

        assertEq(pool.getUserBalance(poolId, alice), 0);
    }

    function test_withdrawDeposit_decrementsTotalDeposited() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);

        vm.prank(alice);
        pool.withdrawDeposit(poolId);

        assertEq(pool.getBalance(poolId), DEPOSIT);
    }

    function test_withdrawDeposit_decrementsParticipantCount() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);

        vm.prank(alice);
        pool.withdrawDeposit(poolId);

        (,,, uint256 count,) = pool.pools(poolId);
        assertEq(count, 1);
    }

    function test_withdrawDeposit_allowsNewParticipantAfterSlotFreed() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        _deposit(bob,   poolId, DEPOSIT);
        _deposit(carol, poolId, DEPOSIT);
        _deposit(dave,  poolId, DEPOSIT);
        _deposit(eve,   poolId, DEPOSIT);

        vm.prank(alice);
        pool.withdrawDeposit(poolId);

        _deposit(frank, poolId, DEPOSIT);
        assertEq(pool.getUserBalance(poolId, frank), DEPOSIT);
    }

    function test_withdrawDeposit_allowsRejoinAfterWithdrawal() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);

        vm.prank(alice);
        pool.withdrawDeposit(poolId);

        _deposit(alice, poolId, DEPOSIT);
        assertEq(pool.getUserBalance(poolId, alice), DEPOSIT);
    }

    function test_withdrawDeposit_emitsEvent() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);

        vm.expectEmit(true, true, false, true);
        emit WithdrawalMade(poolId, alice, DEPOSIT);
        vm.prank(alice);
        pool.withdrawDeposit(poolId);
    }

    function test_withdrawDeposit_revertsIfPoolDoesNotExist() public {
        vm.prank(alice);
        vm.expectRevert("Pool does not exist");
        pool.withdrawDeposit(999);
    }

    function test_withdrawDeposit_revertsIfPoolClosed() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);
        vm.prank(admin);
        pool.cancelPool(poolId);

        vm.prank(alice);
        vm.expectRevert("Pool is not active");
        pool.withdrawDeposit(poolId);
    }

    function test_withdrawDeposit_revertsIfNoDeposit() public {
        uint256 poolId = _createPool();

        vm.prank(alice);
        vm.expectRevert("No deposit");
        pool.withdrawDeposit(poolId);
    }

    function test_withdrawDeposit_cannotWithdrawTwice() public {
        uint256 poolId = _createPool();
        _deposit(alice, poolId, DEPOSIT);

        vm.prank(alice);
        pool.withdrawDeposit(poolId);

        vm.prank(alice);
        vm.expectRevert("No deposit");
        pool.withdrawDeposit(poolId);
    }
}
