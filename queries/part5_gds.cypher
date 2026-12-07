// queries/part5_gds.cypher — графові алгоритми GDS (додаткова частина)
//
// Відхилення від шаблону: на повному датасеті крок "матеріалізувати пари"
// перебирає всі пари фільмів/користувачів через ~1 млн оцінок — це сотні
// мільйонів проміжних рядків, які не вміщаються в heap 2 ГБ. Тому:
//  * для PageRank беремо 500 найпопулярніших фільмів і лише оцінки "5";
//  * для Louvain / Дейкстри — користувачів з userId <= 1000 і оцінки "5".
// Логіка алгоритмів від цього не змінюється, змінюється лише розмір графа.

// ---------------------------------------------------------------------------
// 0. Прибирання після попередніх запусків — скрипт можна запускати повторно
// ---------------------------------------------------------------------------
CALL gds.graph.drop('movieGraph', false) YIELD graphName RETURN graphName;
CALL gds.graph.drop('userSimilarity', false) YIELD graphName RETURN graphName;
CALL gds.graph.drop('userGraph', false) YIELD graphName RETURN graphName;
MATCH ()-[co:CO_RATED]-() DELETE co;
MATCH ()-[sim:SIMILAR]-() DELETE sim;
MATCH (m:Movie) WHERE m.top IS NOT NULL REMOVE m.top;
MATCH (u:User) WHERE u.community IS NOT NULL REMOVE u.community;

// ===========================================================================
// 5.1 PageRank на графі "фільм — фільм"
// ===========================================================================
// Крок 1: ребра CO_RATED між фільмами, які той самий користувач оцінив на 5
// Позначаємо 500 найпопулярніших фільмів тимчасовою властивістю top
MATCH (m:Movie)
WITH m, COUNT { (m)<-[:RATED]-() } AS popularity
ORDER BY popularity DESC
LIMIT 500
SET m.top = true
RETURN count(m) AS top_movies;

MATCH (m1:Movie {top: true})<-[r1:RATED]-(u:User)-[r2:RATED]->(m2:Movie {top: true})
WHERE r1.rating = 5 AND r2.rating = 5
  AND m1.movieId < m2.movieId
WITH m1, m2, count(u) AS weight
ORDER BY weight DESC
LIMIT 50000
MERGE (m1)-[co:CO_RATED]-(m2)
SET co.weight = weight
RETURN count(*) AS co_rated_edges;

// Крок 2: проєкція в пам'ять GDS
CALL gds.graph.project(
  'movieGraph',
  'Movie',
  { CO_RATED: { orientation: 'UNDIRECTED', properties: 'weight' } }
)
YIELD graphName, nodeCount, relationshipCount
RETURN graphName, nodeCount, relationshipCount;

// Крок 3: PageRank з вагами ребер (більше спільних "п'ятірок" — сильніший зв'язок)
CALL gds.pageRank.stream('movieGraph', {
  relationshipWeightProperty: 'weight',
  maxIterations: 20,
  dampingFactor: 0.85
})
YIELD nodeId, score
WITH gds.util.asNode(nodeId) AS m, score
WHERE COUNT { (m)-[:CO_RATED]-() } > 0
RETURN m.title AS title, m.year AS year, round(score, 4) AS pageRank,
       COUNT { (m)<-[:RATED]-() } AS ratings,
       COUNT { (m)-[:CO_RATED]-() } AS coRatedNeighbours
ORDER BY pageRank DESC
LIMIT 10;

// Для порівняння: найпопулярніші за кількістю оцінок серед тих самих фільмів
MATCH (m:Movie)
WHERE COUNT { (m)-[:CO_RATED]-() } > 0
RETURN m.title AS title, COUNT { (m)<-[:RATED]-() } AS ratings
ORDER BY ratings DESC
LIMIT 10;

// Крок 4: прибирання
CALL gds.graph.drop('movieGraph') YIELD graphName RETURN graphName;
MATCH ()-[co:CO_RATED]-() DELETE co;
MATCH (m:Movie {top: true}) REMOVE m.top;

// ===========================================================================
// 5.2 Louvain: спільноти користувачів
// ===========================================================================
// Крок 1: ребра SIMILAR між користувачами (userId <= 1000), що обидва поставили "5" тому самому фільму
MATCH (u1:User)-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User)
WHERE u1.userId <= 1000 AND u2.userId <= 1000
  AND r1.rating = 5 AND r2.rating = 5
  AND u1.userId < u2.userId
WITH u1, u2, count(m) AS weight
ORDER BY weight DESC
LIMIT 50000
MERGE (u1)-[sim:SIMILAR]-(u2)
SET sim.weight = weight
RETURN count(*) AS similar_edges;

// Крок 2: проєкція
CALL gds.graph.project(
  'userSimilarity',
  'User',
  { SIMILAR: { orientation: 'UNDIRECTED', properties: 'weight' } }
)
YIELD graphName, nodeCount, relationshipCount
RETURN graphName, nodeCount, relationshipCount;

// Крок 3: Louvain, результат пишемо у властивість community
CALL gds.louvain.write('userSimilarity', {
  relationshipWeightProperty: 'weight',
  writeProperty: 'community'
})
YIELD communityCount, modularity, ranLevels
RETURN communityCount, round(modularity, 4) AS modularity, ranLevels;

// Крок 4а: 10 найбільших спільнот (ізольовані вузли без ребер не рахуємо)
MATCH (u:User)
WHERE u.community IS NOT NULL AND COUNT { (u)-[:SIMILAR]-() } > 0
WITH u.community AS community, count(*) AS size
RETURN community, size
ORDER BY size DESC
LIMIT 10;

// Крок 4б: топ-3 жанри кожної з 10 найбільших спільнот.
// Сирі лічильники скрізь дадуть Drama/Comedy (їх просто найбільше), тому
// ранжуємо за lift = частка жанру в спільноті / частка жанру серед усіх
// оцінок >= 4 користувачів вибірки. lift > 1 — спільнота любить жанр більше за середнє.
MATCH (u:User)
WHERE u.community IS NOT NULL AND COUNT { (u)-[:SIMILAR]-() } > 0
WITH u.community AS community, count(*) AS size
ORDER BY size DESC
LIMIT 10
WITH collect(community) AS topCommunities
MATCH (u:User)-[r:RATED]->(:Movie)-[:HAS_GENRE]->(g:Genre)
WHERE u.community IS NOT NULL AND COUNT { (u)-[:SIMILAR]-() } > 0 AND r.rating >= 4
WITH topCommunities, u.community AS community, g.name AS genre, count(*) AS cnt
WITH topCommunities, genre, collect({community: community, cnt: cnt}) AS perCommunity, sum(cnt) AS genreTotal
WITH topCommunities, collect({genre: genre, per: perCommunity, total: genreTotal}) AS genres, sum(genreTotal) AS allTotal
UNWIND genres AS gx
UNWIND gx.per AS p
WITH topCommunities, p.community AS community, gx.genre AS genre, p.cnt AS cnt,
     1.0 * gx.total / allTotal AS globalShare
WHERE community IN topCommunities
WITH community, collect({genre: genre, cnt: cnt, gs: globalShare}) AS items, sum(cnt) AS communityTotal
UNWIND items AS it
WITH community, communityTotal, it.genre AS genre, (1.0 * it.cnt / communityTotal) / it.gs AS lift
ORDER BY community, lift DESC
WITH community, communityTotal, collect(genre + ' (' + toString(round(lift, 2)) + ')')[0..3] AS topGenresByLift
MATCH (u:User {community: community})
WHERE COUNT { (u)-[:SIMILAR]-() } > 0
WITH community, topGenresByLift, count(u) AS size,
     round(avg(u.age), 1) AS avgAgeCode,
     round(100.0 * sum(CASE WHEN u.gender = 'F' THEN 1 ELSE 0 END) / count(u), 1) AS pctFemale
RETURN community, size, topGenresByLift, avgAgeCode, pctFemale
ORDER BY size DESC;

// Крок 5: прибирання (граф SIMILAR лишаємо для 5.3, проєкцію видаляємо)
CALL gds.graph.drop('userSimilarity') YIELD graphName RETURN graphName;

// ===========================================================================
// 5.3 Найкоротший шлях між користувачами (Дейкстра) на графі SIMILAR
// Без relationshipWeightProperty кожне ребро коштує 1, тож totalCost = кількість
// "рукостискань". (weight — це схожість, а не відстань, тому як вартість його не беремо.)
// ===========================================================================
CALL gds.graph.project(
  'userGraph',
  'User',
  { SIMILAR: { orientation: 'UNDIRECTED', properties: 'weight' } }
)
YIELD graphName, nodeCount, relationshipCount
RETURN graphName, nodeCount, relationshipCount;

// Кілька пар: найбільш і найменш зв'язані користувачі графа SIMILAR
MATCH (u:User)
WITH u, COUNT { (u)-[:SIMILAR]-() } AS deg
WHERE deg > 0
WITH u, deg ORDER BY deg DESC
WITH collect(u) AS byDeg
WITH byDeg[0] AS hub, byDeg[size(byDeg) - 1] AS leaf1, byDeg[size(byDeg) - 2] AS leaf2,
     byDeg[toInteger(size(byDeg) / 2)] AS mid
UNWIND [[hub, leaf1], [leaf1, leaf2], [mid, leaf1], [hub, mid]] AS pair
WITH pair[0] AS a, pair[1] AS b
CALL gds.shortestPath.dijkstra.stream('userGraph', {
  sourceNode: a,
  targetNode: b
})
YIELD totalCost, nodeIds
RETURN a.userId AS userA, b.userId AS userB, totalCost AS hops,
       [id IN nodeIds | gds.util.asNode(id).userId] AS path;

// Середня довжина шляху: від 5 випадкових джерел до всіх досяжних користувачів
MATCH (u:User)
WHERE COUNT { (u)-[:SIMILAR]-() } > 0
WITH u ORDER BY u.userId
WITH collect(u) AS users
UNWIND [users[0], users[toInteger(size(users) * 0.25)], users[toInteger(size(users) * 0.5)],
        users[toInteger(size(users) * 0.75)], users[size(users) - 1]] AS src
CALL gds.allShortestPaths.dijkstra.stream('userGraph', { sourceNode: src })
YIELD targetNode, totalCost
WHERE targetNode <> id(src)
RETURN src.userId AS source, count(*) AS reachable,
       round(avg(totalCost), 2) AS avgHops, max(totalCost) AS maxHops;

MATCH (u:User)
RETURN count(CASE WHEN COUNT { (u)-[:SIMILAR]-() } > 0 THEN 1 END) AS usersInSimilarityGraph;

CALL gds.graph.drop('userGraph') YIELD graphName RETURN graphName;
MATCH ()-[sim:SIMILAR]-() DELETE sim;
MATCH (u:User) WHERE u.community IS NOT NULL REMOVE u.community;
