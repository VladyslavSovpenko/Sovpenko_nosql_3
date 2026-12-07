#!/usr/bin/env bash
# Повний прогін: MovieLens 1M -> CSV -> Neo4j (Docker) -> частини 2–5. Вивід -> logs/
set -u
cd "$(dirname "$0")"
mkdir -p logs import
exec > >(tee logs/run.log) 2>&1

echo "== 1. Датасет MovieLens 1M =="
if [ ! -d ml-1m ]; then
  curl -L --fail -o ml-1m.zip https://files.grouplens.org/datasets/movielens/ml-1m.zip || exit 1
  unzip -q ml-1m.zip || exit 1
fi
python3 convert.py ml-1m || exit 1
wc -l import/*.csv

echo "== 2. Neo4j у Docker =="
if docker compose version >/dev/null 2>&1; then DC="docker compose"; else DC="docker-compose"; fi
$DC up -d || exit 1
# CSV копіюємо в контейнер, а не монтуємо: entrypoint Neo4j робить chown змонтованих
# папок, а файлова система Colima/Docker Desktop на macOS цього не дозволяє -> контейнер падає
CS="docker exec -i neo4j_movielens cypher-shell -u neo4j -p password123"
echo -n "Чекаємо Neo4j (плагіни APOC і GDS завантажуються при першому старті)"
for i in $(seq 1 90); do
  if echo "RETURN 1;" | $CS >/dev/null 2>&1; then echo " готово"; break; fi
  echo -n "."; sleep 3
done
docker cp import/. neo4j_movielens:/var/lib/neo4j/import/ || exit 1
echo "RETURN apoc.version() AS apoc, gds.version() AS gds;" | $CS --format plain || exit 1

run() {
  echo; echo "== $1 =="
  local start=$(date +%s)
  $CS --format verbose < "$2" 2>&1 | tee "logs/$1.log"
  local rc=${PIPESTATUS[0]}
  echo "($1: $(( $(date +%s) - start )) с, exit $rc)" | tee -a "logs/$1.log"
  return $rc
}

run part2_load        queries/part2_load.cypher                || exit 1
run part3             queries/part3.cypher              || exit 1
run part4_supernodes  queries/part4_supernodes.cypher   || exit 1
run part5_gds         queries/part5_gds.cypher          # додаткова частина: не зупиняємось при помилці

echo; echo "== ГОТОВО =="
echo "Neo4j Browser: http://localhost:7474 (neo4j / password123)"
