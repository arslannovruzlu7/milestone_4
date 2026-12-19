// =====================================================================
// CampusFix | Milestone 4 | mongodb_part.js
// NoSQL komponenti: "notifications" kolleksiyası (bildirişlər)
// İcra:  mongosh "mongodb://localhost:27017" mongodb_part.js
//        (və ya mongosh-da:  load("mongodb_part.js"))
// =====================================================================
const dbc = db.getSiblingDB("campusfix");

// ---------- 1. Kolleksiyanın yaradılması (təmiz başlanğıc) ----------
dbc.notifications.drop();
dbc.createCollection("notifications");

// ---------- 2. insertMany: 10 sənəd (hər tipin FƏRQLİ meta strukturu var) ----------
dbc.notifications.insertMany([
  { ticketNo: "CF-2612-0011", type: "new_ticket", read: false, ts: ISODate("2026-12-13T10:15:00Z"),
    audience: { role: "admin", dept: "Texniki Nasazlıq" },
    meta: { priority: "Kritik", hazard: true, building: "A Korpus", room: 117,
            aiSteps: ["Elektrik təchizatını söndürün", "Ərazini təcrid edin", "Elektrikçi çağırın"] } },
  { ticketNo: "CF-2612-0011", type: "status_change", read: false, ts: ISODate("2026-12-13T10:40:00Z"),
    audience: { role: "user", dept: null },
    meta: { from: "Yeni müraciət", to: "Qəbul edildi", by: "texniki@campusfix.com" } },
  { ticketNo: "CF-2612-0011", type: "status_change", read: true, ts: ISODate("2026-12-13T12:05:00Z"),
    audience: { role: "user", dept: null },
    meta: { from: "Qəbul edildi", to: "Baxılır", by: "texniki@campusfix.com" } },
  { ticketNo: "CF-2611-0004", type: "overdue", read: false, ts: ISODate("2026-12-14T08:00:00Z"),
    audience: { role: "admin", dept: "Texniki Nasazlıq" },
    meta: { hoursLate: 36, priority: "Kritik", assignee: "Samir H." } },
  { ticketNo: "CF-2611-0013", type: "overdue", read: false, ts: ISODate("2026-12-14T08:00:00Z"),
    audience: { role: "admin", dept: "Kitabxana" },
    meta: { hoursLate: 12, priority: "Kritik", assignee: "Aynur K." } },
  { ticketNo: "CF-2611-0001", type: "rating", read: true, ts: ISODate("2026-11-03T09:10:00Z"),
    audience: { role: "admin", dept: "Texniki Nasazlıq" },
    meta: { rating: 5, comment: "Problem tez həll olundu, təşəkkürlər" } },
  { ticketNo: "CF-2611-0015", type: "rating", read: true, ts: ISODate("2026-11-17T15:30:00Z"),
    audience: { role: "admin", dept: "İnsan Resursları" },
    meta: { rating: 3, comment: "Gec cavab verildi" } },
  { ticketNo: "CF-2612-0003", type: "photo_added", read: false, ts: ISODate("2026-12-05T11:20:00Z"),
    audience: { role: "admin", dept: "İT Problemi" },
    meta: { photos: ["img_0031.jpg", "img_0032.jpg"], sizeKB: [412, 388] } },
  { ticketNo: "CF-2611-0020", type: "approval_pending", read: false, ts: ISODate("2026-11-21T19:00:00Z"),
    audience: { role: "admin", dept: "İnsan Resursları" },
    meta: { resolvedBy: "ir@campusfix.com", autoApproveAfterHours: 2 } },
  { ticketNo: "CF-2611-0023", type: "auto_approved", read: true, ts: ISODate("2026-11-25T01:30:00Z"),
    audience: { role: "user", dept: null },
    meta: { reason: "Admin 2 saat ərzində cavab vermədi", finalStatus: "Bağlandı" } }
]);

print("Daxil edilən sənəd sayı: " + dbc.notifications.countDocuments());

// ---------- 3. Sorğu 1 (find + filtr + sıralama) ----------
// Oxunmamış və Texniki Nasazlıq şöbəsinə aid bildirişlər, ən yenilər əvvəl
printjson(
  dbc.notifications.find(
    { read: false, "audience.dept": "Texniki Nasazlıq" },
    { _id: 0, ticketNo: 1, type: 1, ts: 1, meta: 1 }
  ).sort({ ts: -1 }).toArray()
);

// ---------- 4. Sorğu 2 (aggregate) ----------
// Bildiriş tipi üzrə say və oxunmamışların sayı
printjson(
  dbc.notifications.aggregate([
    { $group: { _id: "$type",
                total:  { $sum: 1 },
                unread: { $sum: { $cond: [{ $eq: ["$read", false] }, 1, 0] } } } },
    { $sort: { total: -1, _id: 1 } }
  ]).toArray()
);

// ---------- 5. Bonus: indekslər ----------
dbc.notifications.createIndex({ ticketNo: 1, ts: -1 });                              // müraciətin bildiriş tarixçəsi
dbc.notifications.createIndex({ ts: 1 }, { expireAfterSeconds: 60 * 60 * 24 * 90 });  // TTL: 90 gündən köhnələr avtomatik silinir
