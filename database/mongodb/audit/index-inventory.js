// Read-only inventory. No document IDs, credentials, collection documents or
// explain literals are printed. This does not create or drop indexes.
const target = db.getSiblingDB("pacus");
const family = ObjectId("000000000000000000000001");
const profile = ObjectId("000000000000000000000002");
const cursor = ObjectId("000000000000000000000003");
const checks = [
  { collection: "chat_messages", filter: { familyId: family, _id: { $gt: cursor } }, sort: { _id: 1 }, candidate: { familyId: 1, _id: 1 } },
  { collection: "chat_messages", filter: { familyId: family, kind: "request", requestStatus: "pending" }, sort: {}, candidate: { familyId: 1, kind: 1, requestStatus: 1 } },
  { collection: "daily_routines", filter: { userId: family, status: 1 }, sort: { date: -1 }, candidate: { userId: 1, status: 1, date: -1 } },
  { collection: "point_transactions", filter: { userId: family, taskId: "water:synthetic:2026-01-01" }, sort: {}, candidate: { userId: 1, taskId: 1 } },
  { collection: "store_items", filter: { userId: family, active: true }, sort: { cost: 1 }, candidate: { userId: 1, active: 1, cost: 1 } },
  { collection: "redemptions", filter: { userId: family, status: 0 }, sort: { requestedAt: 1 }, candidate: { userId: 1, status: 1, requestedAt: 1 } },
  { collection: "water_intakes", filter: { familyId: family, actorId: profile, date: "2026-01-01" }, sort: { occurredAt: -1 }, candidate: { familyId: 1, actorId: 1, date: 1, occurredAt: -1 } }
];
function collectStages(node, stages, names) {
  if (!node || typeof node !== "object") return;
  if (typeof node.stage === "string") stages.add(node.stage);
  if (typeof node.indexName === "string") names.add(node.indexName);
  Object.values(node).forEach(value => collectStages(value, stages, names));
}
for (const name of [...new Set(checks.map(x => x.collection))]) {
  if (!target.getCollectionNames().includes(name)) {
    print(JSON.stringify({ collection: name, status: "absent" }));
    continue;
  }
  print(JSON.stringify({ collection: name, indexes: target.getCollection(name).getIndexes().map(i => ({
    name: i.name, key: i.key, unique: Boolean(i.unique)
  })) }));
}
for (const check of checks) {
  if (!target.getCollectionNames().includes(check.collection)) continue;
  const plan = target.getCollection(check.collection).find(check.filter).sort(check.sort).limit(30).explain("queryPlanner");
  const stages = new Set(), names = new Set();
  collectStages(plan.queryPlanner?.winningPlan, stages, names);
  print(JSON.stringify({ collection: check.collection, candidate: check.candidate,
    stages: [...stages], selectedIndexes: [...names], syntheticQuery: true }));
}
print("Read-only audit complete. Confirm real workload before adding or dropping indexes.");
