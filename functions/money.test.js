const assert = require("assert");
const { commissionOf, technicianNet, toSaspayAmount } = require("./money");

assert.strictEqual(commissionOf(10000, 0.1), 1000);
assert.strictEqual(commissionOf(10001, 0.1), 1000);
assert.strictEqual(technicianNet(10000, 0.1), 9000);
assert.strictEqual(commissionOf(0, 0.1), 0);
assert.strictEqual(toSaspayAmount(2500), "2500.00");
console.log("money.test.js ok");
