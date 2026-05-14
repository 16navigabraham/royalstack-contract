// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/Pool.sol";

contract MockToken {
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

// ─────────────────────────────────────────────────────────────────────────────
// Fuzz Tests
// ─────────────────────────────────────────────────────────────────────────────
contract PoolFuzzTest is Test {
    Pool pool;
    MockToken token;

    address admin    = makeAddr("admin");
    address treasury = makeAddr("treasury");
    address alice    = makeAddr("alice");
    address bob      = makeAddr("bob");

    function setUp() public {
        token = new MockToken();
        vm.prank(admin);
        pool = new Pool(admin, address(token), treasury);
    }

    function _createPool() internal returns (uint256) {
        vm.prank(admin);
        return pool.createPool();
    }

    function _deposit(address user, uint256 poolId, uint256 amount) internal {
        token.mint(user, amount);
        vm.prank(user);
        token.approve(address(pool), amount);
        vm.prank(user);
        pool.deposit(poolId, amount);
    }

    // any non-zero deposit is reflected exactly in user balance
    function test_fuzz_deposit_userBalanceMatchesAmount(uint256 amount) public {
        amount = bound(amount, 1, 1_000_000e18);
        uint256 poolId = _createPool();
        _deposit(alice, poolId, amount);
        assertEq(pool.getUserBalance(poolId, alice), amount);
    }

    // any non-zero deposit is reflected exactly in pool total
    function test_fuzz_deposit_totalDepositedMatchesAmount(uint256 amount) public {
        amount = bound(amount, 1, 1_000_000e18);
        uint256 poolId = _createPool();
        _deposit(alice, poolId, amount);
        assertEq(pool.getBalance(poolId), amount);
    }

    // tokens in contract always equal the deposit amount
    function test_fuzz_deposit_contractReceivesExactTokens(uint256 amount) public {
        amount = bound(amount, 1, 1_000_000e18);
        uint256 poolId = _createPool();
        _deposit(alice, poolId, amount);
        assertEq(token.balanceOf(address(pool)), amount);
    }

    // multiple deposits from same user accumulate correctly
    function test_fuzz_deposit_accumulatesAcrossMultipleDeposits(uint256 a, uint256 b) public {
        a = bound(a, 1, 500_000e18);
        b = bound(b, 1, 500_000e18);
        uint256 poolId = _createPool();
        _deposit(alice, poolId, a);
        _deposit(alice, poolId, b);
        assertEq(pool.getUserBalance(poolId, alice), a + b);
        assertEq(pool.getBalance(poolId), a + b);
    }

    // winner receives pot minus 10% fee; fee + net always equals the full pot
    function test_fuzz_awardPot_feeIsOnFullPot(uint256 a, uint256 b) public {
        a = bound(a, 1, 500_000e18);
        b = bound(b, 1, 500_000e18);
        uint256 poolId = _createPool();
        _deposit(alice, poolId, a);
        _deposit(bob,   poolId, b);
        uint256 pot = a + b;

        uint256 aliceBefore    = token.balanceOf(alice);
        uint256 treasuryBefore = token.balanceOf(treasury);

        vm.prank(admin);
        pool.awardPot(poolId, alice);

        uint256 aliceReceived    = token.balanceOf(alice)    - aliceBefore;
        uint256 treasuryReceived = token.balanceOf(treasury) - treasuryBefore;

        // net + fee = full pot (not just winner's deposit)
        assertEq(aliceReceived + treasuryReceived, pot);
        // fee is floor(pot / 10)
        assertEq(treasuryReceived, pot / 10);
        // net is the remainder
        assertEq(aliceReceived, pot - pot / 10);
    }

    // withdrawal always returns the exact deposited amount
    function test_fuzz_withdrawDeposit_returnsExactAmount(uint256 amount) public {
        amount = bound(amount, 1, 1_000_000e18);
        uint256 poolId = _createPool();
        _deposit(alice, poolId, amount);

        uint256 before = token.balanceOf(alice);
        vm.prank(alice);
        pool.withdrawDeposit(poolId);

        assertEq(token.balanceOf(alice), before + amount);
    }

    // after withdrawal, total deposited decrements exactly
    function test_fuzz_withdrawDeposit_decrementsTotalDeposited(uint256 a, uint256 b) public {
        a = bound(a, 1, 500_000e18);
        b = bound(b, 1, 500_000e18);
        uint256 poolId = _createPool();
        _deposit(alice, poolId, a);
        _deposit(bob,   poolId, b);

        vm.prank(alice);
        pool.withdrawDeposit(poolId);

        assertEq(pool.getBalance(poolId), b);
    }

    // 6th unique depositor always reverts regardless of amounts
    function test_fuzz_deposit_sixthParticipantAlwaysReverts(
        uint256 a, uint256 b, uint256 c, uint256 d, uint256 e, uint256 f
    ) public {
        a = bound(a, 1, 100e18); b = bound(b, 1, 100e18);
        c = bound(c, 1, 100e18); d = bound(d, 1, 100e18);
        e = bound(e, 1, 100e18); f = bound(f, 1, 100e18);

        uint256 poolId = _createPool();
        address[6] memory users = [
            makeAddr("u1"), makeAddr("u2"), makeAddr("u3"),
            makeAddr("u4"), makeAddr("u5"), makeAddr("u6")
        ];
        uint256[6] memory amounts = [a, b, c, d, e, f];

        for (uint256 i = 0; i < 5; i++) {
            _deposit(users[i], poolId, amounts[i]);
        }

        token.mint(users[5], f);
        vm.prank(users[5]);
        token.approve(address(pool), f);
        vm.prank(users[5]);
        vm.expectRevert("Pool participant limit exceeded");
        pool.deposit(poolId, f);
    }

    // sum of two participants balances always equals pool total
    function test_fuzz_twoDepositors_sumMatchesPoolTotal(uint256 a, uint256 b) public {
        a = bound(a, 1, 500_000e18);
        b = bound(b, 1, 500_000e18);
        uint256 poolId = _createPool();
        _deposit(alice, poolId, a);
        _deposit(bob,   poolId, b);
        assertEq(
            pool.getUserBalance(poolId, alice) + pool.getUserBalance(poolId, bob),
            pool.getBalance(poolId)
        );
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Invariant Handler
// ─────────────────────────────────────────────────────────────────────────────
contract PoolHandler is Test {
    Pool public pool;
    MockToken public token;
    address public admin;
    address public treasury;

    address[] public actors;
    uint256[] public createdPoolIds;

    // ghost variable: tracks net tokens that should be in the contract
    uint256 public ghost_contractBalance;

    constructor(Pool _pool, MockToken _token, address _admin, address _treasury) {
        pool     = _pool;
        token    = _token;
        admin    = _admin;
        treasury = _treasury;

        for (uint256 i = 0; i < 5; i++) {
            address a = address(uint160(uint256(keccak256(abi.encodePacked("actor", i)))));
            actors.push(a);
            token.mint(a, 1_000_000e18);
            vm.prank(a);
            token.approve(address(pool), type(uint256).max);
        }
    }

    function createPool() external {
        vm.prank(admin);
        uint256 poolId = pool.createPool();
        createdPoolIds.push(poolId);
    }

    function deposit(uint256 actorSeed, uint256 poolSeed, uint256 amount) external {
        if (createdPoolIds.length == 0) return;
        amount = bound(amount, 1, 1_000e18);
        address actor  = actors[actorSeed % actors.length];
        uint256 poolId = createdPoolIds[poolSeed % createdPoolIds.length];

        if (token.balanceOf(actor) < amount) {
            token.mint(actor, amount);
            vm.prank(actor);
            token.approve(address(pool), type(uint256).max);
        }

        vm.prank(actor);
        try pool.deposit(poolId, amount) {
            ghost_contractBalance += amount;
        } catch {}
    }

    function withdrawDeposit(uint256 actorSeed, uint256 poolSeed) external {
        if (createdPoolIds.length == 0) return;
        address actor  = actors[actorSeed % actors.length];
        uint256 poolId = createdPoolIds[poolSeed % createdPoolIds.length];

        uint256 userBal = pool.getUserBalance(poolId, actor);

        vm.prank(actor);
        try pool.withdrawDeposit(poolId) {
            ghost_contractBalance -= userBal;
        } catch {}
    }

    function awardPot(uint256 actorSeed, uint256 poolSeed) external {
        if (createdPoolIds.length == 0) return;
        address actor  = actors[actorSeed % actors.length];
        uint256 poolId = createdPoolIds[poolSeed % createdPoolIds.length];

        uint256 poolBal = pool.getBalance(poolId);

        vm.prank(admin);
        try pool.awardPot(poolId, actor) {
            ghost_contractBalance -= poolBal;
        } catch {}
    }

    function cancelPool(uint256 poolSeed) external {
        if (createdPoolIds.length == 0) return;
        uint256 poolId = createdPoolIds[poolSeed % createdPoolIds.length];

        uint256 poolBal = pool.getBalance(poolId);

        vm.prank(admin);
        try pool.cancelPool(poolId) {
            ghost_contractBalance -= poolBal;
        } catch {}
    }

    function poolCount() external view returns (uint256) {
        return createdPoolIds.length;
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Invariant Tests
// ─────────────────────────────────────────────────────────────────────────────
contract PoolInvariantTest is Test {
    Pool        public pool;
    MockToken   public token;
    PoolHandler public handler;

    address admin    = makeAddr("admin");
    address treasury = makeAddr("treasury");

    function setUp() public {
        token   = new MockToken();
        vm.prank(admin);
        pool    = new Pool(admin, address(token), treasury);
        handler = new PoolHandler(pool, token, admin, treasury);
        targetContract(address(handler));
    }

    // contract token balance always equals sum of all outstanding pool deposits
    function invariant_tokenBalanceMatchesGhostTracking() public view {
        assertEq(token.balanceOf(address(pool)), handler.ghost_contractBalance());
    }

    // sum of all pool.totalDeposited always equals ghost tracking
    function invariant_sumOfPoolBalancesMatchesGhost() public view {
        uint256 sum = 0;
        uint256 count = handler.poolCount();
        for (uint256 i = 0; i < count; i++) {
            uint256 poolId = handler.createdPoolIds(i);
            sum += pool.getBalance(poolId);
        }
        assertEq(sum, handler.ghost_contractBalance());
    }

    // participantCount never exceeds 5 for any pool, under any sequence of calls
    function invariant_participantCountNeverExceedsFive() public view {
        uint256 count = handler.poolCount();
        for (uint256 i = 0; i < count; i++) {
            uint256 poolId = handler.createdPoolIds(i);
            (,,, uint256 participantCount,) = pool.pools(poolId);
            assertLe(participantCount, 5, "participantCount exceeded 5");
        }
    }

    // contract never holds more tokens than were deposited (no inflation)
    function invariant_noTokenInflation() public view {
        assertLe(token.balanceOf(address(pool)), handler.ghost_contractBalance());
    }
}
