// queries/part3.cypher — запити різної складності

// ===========================================================================
// Запит 1. Фільми жанру Thriller із середнім рейтингом > 4.0
// Мінімум 20 оцінок: без порогу в топ потрапляють фільми з 1–2 оцінками "5",
// і середнє нічого не говорить про якість.
// ===========================================================================
MATCH (:Genre {name: 'Thriller'})<-[:HAS_GENRE]-(m:Movie)<-[r:RATED]-(:User)
WITH m, avg(r.rating) AS avgRating, count(r) AS ratings
WHERE avgRating > 4.0 AND ratings >= 20
RETURN m.title AS title, m.year AS year, round(avgRating, 2) AS avgRating, ratings
ORDER BY avgRating DESC, ratings DESC;

// ===========================================================================
// Запит 2. Користувачі, які поставили "5" більш ніж 50 фільмам
// ===========================================================================
MATCH (u:User)-[r:RATED]->(:Movie)
WHERE r.rating = 5
WITH u, count(r) AS fives
WHERE fives > 50
RETURN count(u) AS users_with_more_than_50_fives;

MATCH (u:User)-[r:RATED]->(:Movie)
WHERE r.rating = 5
WITH u, count(r) AS fives
WHERE fives > 50
RETURN u.userId AS userId, u.gender AS gender, u.age AS age, fives
ORDER BY fives DESC
LIMIT 10;

// ===========================================================================
// Запит 3. Фільми, які обидва користувачі (1 і 2) оцінили на >= 4
// Шаблон "трикутника": один вузол Movie з'єднаний з обома користувачами.
// ===========================================================================
MATCH (u1:User {userId: 1})-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User {userId: 2})
WHERE r1.rating >= 4 AND r2.rating >= 4
RETURN m.title AS title, m.year AS year, r1.rating AS user1, r2.rating AS user2
ORDER BY title;

// ===========================================================================
// Запит 4. Жанри, фільми яких стабільно отримують високі оцінки
// "Стабільно" = високе середнє + мала дисперсія + велика частка оцінок 4–5.
// ===========================================================================
MATCH (g:Genre)<-[:HAS_GENRE]-(:Movie)<-[r:RATED]-(:User)
WITH g,
     avg(r.rating) AS avgRating,
     stDev(r.rating) AS sd,
     count(r) AS ratings,
     sum(CASE WHEN r.rating >= 4 THEN 1 ELSE 0 END) AS high
RETURN g.name AS genre,
       round(avgRating, 3) AS avgRating,
       round(sd, 3) AS stdDev,
       ratings,
       round(100.0 * high / ratings, 1) AS pctHigh
ORDER BY avgRating DESC;

// ===========================================================================
// Запит 5. Рекомендації для користувача 1: "користувачі зі схожими смаками
// також високо оцінили"
//  1) сусіди — ті, хто оцінив на >= 4 ті самі фільми, що й user 1 (на >= 4);
//     беремо 30 найбільш схожих (за кількістю спільних улюблених фільмів);
//  2) кандидати — фільми, які сусіди оцінили на >= 4, а user 1 не дивився;
//  3) ранжуємо за кількістю сусідів-"голосів" і їхньою схожістю.
// ===========================================================================
MATCH (me:User {userId: 1})-[r1:RATED]->(m:Movie)<-[r2:RATED]-(other:User)
WHERE r1.rating >= 4 AND r2.rating >= 4 AND other <> me
WITH me, other, count(m) AS common
ORDER BY common DESC
LIMIT 30
MATCH (other)-[r:RATED]->(rec:Movie)
WHERE r.rating >= 4 AND NOT EXISTS { (me)-[:RATED]->(rec) }
WITH rec, count(DISTINCT other) AS neighbours, sum(common) AS similarityScore, avg(r.rating) AS avgRating
RETURN rec.title AS title, rec.year AS year, neighbours, similarityScore, round(avgRating, 2) AS avgRating
ORDER BY neighbours DESC, similarityScore DESC
LIMIT 10;

// ===========================================================================
// Запит 6. Найкоротший ланцюжок між двома користувачами через спільні фільми
// Шлях іде по ребрах RATED у будь-якому напрямку: User - Movie - User - ...
// ===========================================================================
MATCH (a:User {userId: 1}), (b:User {userId: 6040})
MATCH p = shortestPath((a)-[:RATED*..10]-(b))
RETURN length(p) AS hops,
       [n IN nodes(p) | CASE WHEN n:User THEN 'User ' + toString(n.userId) ELSE n.title END] AS chain;

// Кілька пар, включно з найменш активними користувачами (мінімум оцінок)
MATCH (u:User)
WITH u, COUNT { (u)-[:RATED]->() } AS cnt
ORDER BY cnt ASC
LIMIT 2
WITH collect(u) AS quiet
WITH quiet[0] AS q1, quiet[1] AS q2
MATCH (busy:User {userId: 4169})
UNWIND [[q1, q2], [q1, busy], [busy, q2]] AS pair
WITH pair[0] AS a, pair[1] AS b
MATCH p = shortestPath((a)-[:RATED*..10]-(b))
RETURN a.userId AS userA, COUNT { (a)-[:RATED]->() } AS ratingsA,
       b.userId AS userB, COUNT { (b)-[:RATED]->() } AS ratingsB,
       length(p) AS hops,
       [n IN nodes(p) | CASE WHEN n:User THEN 'User ' + toString(n.userId) ELSE n.title END] AS chain;
