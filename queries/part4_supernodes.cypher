// queries/part4_supernodes.cypher — пошук супервузлів

// ===========================================================================
// Крок 1. Вузли з найбільшою кількістю зв'язків (усі типи, обидва напрямки)
// COUNT { (n)--() } читає ступінь вузла з метаданих, без обходу ребер.
// ===========================================================================
MATCH (n)
WHERE n:User OR n:Movie OR n:Genre
WITH n, labels(n)[0] AS label, COUNT { (n)--() } AS degree
RETURN label,
       coalesce(n.title, n.name, 'User ' + toString(n.userId)) AS node,
       degree
ORDER BY degree DESC
LIMIT 15;

// ===========================================================================
// Крок 2. Розподіл ступенів по мітках — щоб "аномально великий" мав мірило
// ===========================================================================
MATCH (m:Movie)
WITH COUNT { (m)<-[:RATED]-() } AS d
RETURN 'Movie (RATED in)' AS nodes, count(*) AS n, round(avg(d), 1) AS avg,
       percentileDisc(d, 0.5) AS median, percentileDisc(d, 0.99) AS p99, max(d) AS max;

MATCH (u:User)
WITH COUNT { (u)-[:RATED]->() } AS d
RETURN 'User (RATED out)' AS nodes, count(*) AS n, round(avg(d), 1) AS avg,
       percentileDisc(d, 0.5) AS median, percentileDisc(d, 0.99) AS p99, max(d) AS max;

MATCH (g:Genre)
WITH g, COUNT { (g)<-[:HAS_GENRE]-() } AS movies
OPTIONAL MATCH (g)<-[:HAS_GENRE]-(:Movie)<-[r:RATED]-()
WITH g, movies, count(r) AS ratingsBehind
RETURN g.name AS genre, movies, ratingsBehind
ORDER BY movies DESC;

// ===========================================================================
// Крок 3. Ціна супервузла: однаковий запит через великий і малий жанр.
// PROFILE показує кількість db hits — скільки роботи виконала база.
// ===========================================================================
PROFILE
MATCH (:Genre {name: 'Drama'})<-[:HAS_GENRE]-(m:Movie)<-[r:RATED]-(:User)
WHERE r.rating = 5
RETURN count(r) AS fives_drama;

PROFILE
MATCH (:Genre {name: 'Film-Noir'})<-[:HAS_GENRE]-(m:Movie)<-[r:RATED]-(:User)
WHERE r.rating = 5
RETURN count(r) AS fives_film_noir;
