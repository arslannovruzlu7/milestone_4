/* =====================================================================
   lab12_university.js
   Laboratoriya işi (Mövzu 12): NoSQL və MongoDB
   Ad Soyad: Ad Soyad            Qrup: KOM24X        Tələbə №: XXXXXXX
   Verilənlər bazası: sampledb   (University sxemi - Şəkil 10.2, Tapşırıq 10.2)

   İŞƏ SALMA (mongosh daxilində):
       load("lab12_university.js")
   və ya terminaldan:
       mongosh lab12_university.js
   Skript təkrar işlədilə bilər (əvvəlcə kolleksiyaları sıfırlayır).
   ===================================================================== */

// load() / mongosh faylı daxilində "use" işləmir, ona görə:
db = db.getSiblingDB("sampledb");

function title(t) { print("\n=== " + t + " ==="); }

/* ---------------------------------------------------------------------
   MƏRHƏLƏ 1. Verilənlər bazası və kolleksiyaların yaradılması
   --------------------------------------------------------------------- */
title("MƏRHƏLƏ 1: Kolleksiyaların yaradılması");

// mongosh-da interaktiv işlədəndə: show dbs  /  use sampledb  /  show collections
db.student.drop();
db.instructor.drop();
db.student_big.drop();

db.createCollection("student");
db.createCollection("instructor");
printjson(db.getCollectionNames());          // ekvivalent: show collections


/* ---------------------------------------------------------------------
   MƏRHƏLƏ 2. Sənədlərin daxil edilməsi (10 tələbə + 3 müəllim)
   advisors -> massiv, takes -> daxili sənədlər massivi (embedded documents)
   --------------------------------------------------------------------- */
title("MƏRHƏLƏ 2: insertMany");

db.student.insertMany([
  {
    id: "00128",
    name: "Zhang",
    dept_name: "Comp. Sci.",
    tot_cred: 102,
    advisors: ["45565"],
    takes: [
      { course_id: "CS-101", title: "Intro. to Computer Science", sec_id: "1", semester: "Fall", year: 2017, credits: 4, grade: "A" },
      { course_id: "CS-347", title: "Database System Concepts", sec_id: "1", semester: "Fall", year: 2017, credits: 3, grade: "A-" }
    ]
  },
  {
    id: "12345",
    name: "Shankar",
    dept_name: "Comp. Sci.",
    tot_cred: 32,
    advisors: ["45565"],
    takes: [
      { course_id: "CS-101", title: "Intro. to Computer Science", sec_id: "1", semester: "Fall", year: 2017, credits: 4, grade: "C" },
      { course_id: "CS-190", title: "Game Design", sec_id: "2", semester: "Spring", year: 2017, credits: 4, grade: "A" },
      { course_id: "CS-315", title: "Robotics", sec_id: "1", semester: "Spring", year: 2018, credits: 3, grade: "A" }
    ]
  },
  {
    id: "19991",
    name: "Brandt",
    dept_name: "History",
    tot_cred: 80,
    advisors: [],
    takes: [
      { course_id: "HIS-351", title: "World History", sec_id: "1", semester: "Spring", year: 2018, credits: 3, grade: "B" }
    ]
  },
  {
    id: "54321",
    name: "Williams",
    dept_name: "Comp. Sci.",
    tot_cred: 54,
    advisors: ["10101"],
    takes: [
      { course_id: "CS-101", title: "Intro. to Computer Science", sec_id: "1", semester: "Fall", year: 2017, credits: 4, grade: "B+" },
      { course_id: "CS-190", title: "Game Design", sec_id: "2", semester: "Spring", year: 2017, credits: 4, grade: "B" }
    ]
  },
  {
    id: "55739",
    name: "Sanchez",
    dept_name: "Music",
    tot_cred: 38,
    advisors: [],
    takes: [
      { course_id: "MU-199", title: "Music Video Production", sec_id: "1", semester: "Spring", year: 2018, credits: 3, grade: "B-" }
    ]
  },
  {
    id: "70557",
    name: "Snow",
    dept_name: "Physics",
    tot_cred: 0,
    advisors: ["22222"],
    takes: [
      { course_id: "PHY-101", title: "Physical Principles", sec_id: "1", semester: "Fall", year: 2017, credits: 4, grade: "C" }
    ]
  },
  {
    id: "76543",
    name: "Brown",
    dept_name: "Comp. Sci.",
    tot_cred: 58,
    advisors: ["10101"],
    takes: [
      { course_id: "CS-101", title: "Intro. to Computer Science", sec_id: "1", semester: "Fall", year: 2017, credits: 4, grade: "A-" },
      { course_id: "CS-319", title: "Image Processing", sec_id: "2", semester: "Spring", year: 2018, credits: 3, grade: "B+" }
    ]
  },
  {
    id: "76653",
    name: "Aoi",
    dept_name: "Elec. Eng.",
    tot_cred: 60,
    advisors: [],
    takes: [
      { course_id: "EE-181", title: "Intro. to Digital Systems", sec_id: "1", semester: "Spring", year: 2017, credits: 3, grade: "C" }
    ]
  },
  {
    id: "98765",
    name: "Bourikas",
    dept_name: "Elec. Eng.",
    tot_cred: 98,
    advisors: [],
    takes: [
      { course_id: "EE-181", title: "Intro. to Digital Systems", sec_id: "1", semester: "Spring", year: 2017, credits: 3, grade: "B" },
      { course_id: "CS-101", title: "Intro. to Computer Science", sec_id: "1", semester: "Fall", year: 2017, credits: 4, grade: "C+" }
    ]
  },
  {
    id: "98988",
    name: "Tanaka",
    dept_name: "Biology",
    tot_cred: 120,
    advisors: [],
    takes: [
      { course_id: "BIO-101", title: "Intro. to Biology", sec_id: "1", semester: "Summer", year: 2017, credits: 4, grade: "A" },
      { course_id: "BIO-301", title: "Genetics", sec_id: "1", semester: "Summer", year: 2018, credits: 4, grade: "A-" }
    ]
  }
]);

db.instructor.insertMany([
  { id: "45565", name: "Katz",       dept_name: "Comp. Sci.", salary: 75000, advisees: ["00128", "12345"] },
  { id: "10101", name: "Srinivasan", dept_name: "Comp. Sci.", salary: 65000, advisees: ["54321", "76543"] },
  { id: "22222", name: "Einstein",   dept_name: "Physics",    salary: 95000, advisees: ["70557"] }
]);

print("student sənədlərinin sayı   : " + db.student.countDocuments());
print("instructor sənədlərinin sayı: " + db.instructor.countDocuments());


/* ---------------------------------------------------------------------
   MƏRHƏLƏ 3. Oxuma, süzgəcdən keçirmə, sıralama
   --------------------------------------------------------------------- */
title("MƏRHƏLƏ 3.1: find() və findOne()");
db.student.find().forEach(printjson);                 // bütün tələbələr
printjson(db.student.findOne({ id: "12345" }));       // Shankar (takes daxil)

title("MƏRHƏLƏ 3.2: Comp. Sci. və tot_cred >= 50");
db.student.find({ dept_name: "Comp. Sci.", tot_cred: { $gte: 50 } }).forEach(printjson);

title("MƏRHƏLƏ 3.3: advisors 45565 VƏ YA CS-101 götürənlər");
db.student.find({
  $or: [
    { advisors: "45565" },
    { "takes.course_id": "CS-101" }
  ]
}).forEach(printjson);

title("MƏRHƏLƏ 3.4: Proyeksiya + tot_cred azalan sıra");
db.student.find(
  {},
  { _id: 0, id: 1, name: 1, tot_cred: 1 }
).sort({ tot_cred: -1 }).forEach(printjson);


/* ---------------------------------------------------------------------
   MƏRHƏLƏ 4. Yeniləmə və silmə
   --------------------------------------------------------------------- */
title("MƏRHƏLƏ 4.1: updateOne ($push + $inc)");
printjson(db.student.updateOne(
  { id: "12345" },
  {
    $push: { takes: { course_id: "CS-319", title: "Image Processing", sec_id: "2",
                      semester: "Spring", year: 2018, credits: 3, grade: "B+" } },
    $inc:  { tot_cred: 3 }
  }
));
printjson(db.student.findOne({ id: "12345" }, { _id: 0, id: 1, name: 1, tot_cred: 1, takes: 1 }));

title("MƏRHƏLƏ 4.2: deleteOne");
// Əsas 10 sənədi qorumaq üçün əvvəlcə müvəqqəti (test) tələbə əlavə edib sonra silirik.
db.student.insertOne({ id: "99999", name: "TestStudent", dept_name: "Test", tot_cred: 0, advisors: [], takes: [] });
print("Silmədən əvvəl: " + db.student.countDocuments());
printjson(db.student.deleteOne({ id: "99999" }));
print("Silmədən sonra: " + db.student.countDocuments());   // yenə 10


/* ---------------------------------------------------------------------
   MƏRHƏLƏ 5. Aqreqasiya konveyeri
   --------------------------------------------------------------------- */
title("MƏRHƏLƏ 5.1: Kafedralar üzrə statistika ($group, $sort)");
db.student.aggregate([
  { $group: { _id: "$dept_name", student_count: { $sum: 1 }, avg_cred: { $avg: "$tot_cred" } } },
  { $sort:  { avg_cred: -1 } }
]).forEach(printjson);

title("MƏRHƏLƏ 5.2: Fənlər üzrə qeydiyyat ($unwind, $group, $sort)");
db.student.aggregate([
  { $unwind: "$takes" },
  { $group: { _id: "$takes.course_id", title: { $first: "$takes.title" }, enrolled: { $sum: 1 } } },
  { $sort:  { enrolled: -1, _id: 1 } }
]).forEach(printjson);

title("MƏRHƏLƏ 5.3 (əlavə): $match + $unwind + $group - yalnız Comp. Sci. tələbələri");
db.student.aggregate([
  { $match:  { dept_name: "Comp. Sci." } },
  { $unwind: "$takes" },
  { $group:  { _id: "$takes.course_id", enrolled: { $sum: 1 } } },
  { $sort:   { enrolled: -1, _id: 1 } }
]).forEach(printjson);


/* ---------------------------------------------------------------------
   MƏRHƏLƏ 6. İndeksləşdirmə: COLLSCAN vs IXSCAN
   --------------------------------------------------------------------- */
function planSummary(label, cursor) {
  const e = cursor.explain("executionStats");
  const plan = JSON.stringify(e.queryPlanner.winningPlan);
  const stage = plan.includes("IXSCAN") ? "IXSCAN" : (plan.includes("COLLSCAN") ? "COLLSCAN" : "?");
  const s = e.executionStats;
  print(label + " -> mərhələ: " + stage +
        " | nReturned: " + s.nReturned +
        " | totalKeysExamined: " + s.totalKeysExamined +
        " | totalDocsExamined: " + s.totalDocsExamined +
        " | executionTimeMillis: " + s.executionTimeMillis);
  return e;
}

title("MƏRHƏLƏ 6.1: İndeksdən ƏVVƏL");
db.student.dropIndexes();   // yalnız _id indeksi qalır
const before = db.student.find({ dept_name: "Comp. Sci." }).explain("executionStats");
printjson(before);                                          // tam çıxış (ekran görüntüsü üçün)
planSummary("İndeksdən əvvəl ", db.student.find({ dept_name: "Comp. Sci." }));

title("MƏRHƏLƏ 6.1: İndekslərin yaradılması");
print(db.student.createIndex({ dept_name: 1 }));
print(db.student.createIndex({ id: 1 }, { unique: true }));
printjson(db.student.getIndexes());

title("MƏRHƏLƏ 6.1: İndeksdən SONRA");
const after = db.student.find({ dept_name: "Comp. Sci." }).explain("executionStats");
printjson(after);
planSummary("İndeksdən sonra", db.student.find({ dept_name: "Comp. Sci." }));
planSummary("id üzrə axtarış  ", db.student.find({ id: "12345" }));

/* ƏLAVƏ DEMO: 10 sənəddə fərq demək olar ki, görünmür. Fərqi aydın göstərmək
   üçün ayrıca student_big kolleksiyasında 100 000 sintetik sənəd yaradılır.   */
title("MƏRHƏLƏ 6.1 (əlavə): 100 000 sənədli student_big üzərində müqayisə");
const depts = ["Comp. Sci.", "Physics", "History", "Music", "Biology", "Elec. Eng.", "Finance", "Math"];
let batch = [];
for (let i = 0; i < 100000; i++) {
  batch.push({ id: String(100000 + i), name: "S" + i, dept_name: depts[i % depts.length], tot_cred: i % 130 });
  if (batch.length === 10000) { db.student_big.insertMany(batch); batch = []; }
}
print("student_big sənəd sayı: " + db.student_big.countDocuments());
const q = { id: "150000" };                       // nadir (unikal) dəyər üzrə axtarış
planSummary("student_big - indekssiz ", db.student_big.find(q));
db.student_big.createIndex({ id: 1 });
planSummary("student_big - id indeksi", db.student_big.find(q));

/* MƏRHƏLƏ 6.2 və MƏRHƏLƏ 7 nəzəri suallardır; cavablar PDF hesabatdadır. */
print("\nSkript uğurla başa çatdı.");
