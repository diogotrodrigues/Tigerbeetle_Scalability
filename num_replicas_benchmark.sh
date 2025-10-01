#!/bin/bash

TB="./tigerbeetle"
OUT="replica_scaling_results_summary.txt"

echo "" > "$OUT"

# Format a cluster with N replicas
format_cluster() {
  local replica_count="$1"
  echo "Formatting cluster with $replica_count replicas..."
  rm -f ./*.tigerbeetle
  for ((i=0;i<replica_count;i++)); do
    $TB format --cluster=0 --replica-count=$replica_count --replica=$i ./0_$i.tigerbeetle
  done
}

# Start replicas in the current terminal 
start_cluster() {
  local replica_count="$1"
  echo "Starting $replica_count replicas..."
  
  # Build addresses list
  addresses=""
  for ((i=0;i<replica_count;i++)); do
    port=$((3000 + i))
    addresses="${addresses},127.0.0.1:$port"
  done
  addresses="${addresses:1}" 

  # Start each replica 
  for ((i=0;i<replica_count;i++)); do
    echo "Starting replica $i..."
    $TB start --addresses=$addresses ./0_$i.tigerbeetle &
  done

  # Wait until the first replica is ready
  echo "Waiting for cluster to be ready on port 3000..."
  until nc -z 127.0.0.1 3000; do
    sleep 1
  done
  echo "Cluster is ready."
}

# Stop all replicas
stop_cluster() {
  pkill -f "tigerbeetle start"
  sleep 1
}


run_benchmark() {
  local test_name="$1"
  shift
  local flags="$@"
  echo "==== $test_name ===="
  echo "Flags: $flags"

  local result
  result=$($TB benchmark $flags 2>&1 | tee /dev/tty)
  {
    echo "==== $test_name ===="
    echo "Flags: $flags"
    echo "$result" | awk '/batches in/ {p=1} p; /query latency p100/ {print; exit}' | grep -v warning
    echo ""
  } >> "$OUT"
}

# Main loop: test 1 to 6 replicas
for replicas in {1..6}; do
  format_cluster "$replicas"
  start_cluster "$replicas"
  run_benchmark "$replicas replicas" \
    --addresses=$(for i in $(seq 0 $((replicas-1))); do echo -n "127.0.0.1:$((3000+i)),"; done | sed 's/,$//') \
    --clients=16 \
    --account-count=1000 \
    --transfer-count=400000
  stop_cluster
done

echo "All benchmarks complete. Summary saved to $OUT"
