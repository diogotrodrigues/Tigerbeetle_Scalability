#!/bin/bash

# TigerBeetle 3-VM Deployment with RAM Disk
set -e

# Configuration
TB_BINARY="tigerbeetle"
CLUSTER_ID="0"
REPLICA_COUNT=3
TB_PORT=3001

# VMs configuration
INSTANCE_NAMES=("tigerbeetle-0-n4" "tigerbeetle-1-n4" "tigerbeetle-2-n4")
INSTANCE_IPS=("10.128.0.29" "10.128.0.30" "10.128.0.31")
ZONE="us-central1-a"
PROJECT="tigerbeetle"

# RAM Disk configuration
RAM_DISK_SIZE="64G"
RAM_DISK_MOUNT_PATH="/mnt/ramdisk"

# Benchmark configuration
BENCHMARK_CLIENTS=4
ACCOUNT_COUNT=100000
TRANSFER_COUNT=25000000
DISTRIBUTION="zipfian" 
HOT_ACCOUNT_NUMBER=1000
HOT_TRANSFER_PERCENTAGE=80
SEED=42
GRID_CACHE_SIZE='10GiB'
OUTPUT_FILE="n4_v3_results.txt"

# Build TigerBeetle
build_tigerbeetle() {
    echo "Building TigerBeetle..."
    zig build -Drelease -Dtarget=x86_64-linux
}

# Deploy to VMs
deploy_to_vms() {
    echo "Deploying to VMs..."
    for instance in "${INSTANCE_NAMES[@]}"; do
        gcloud compute scp $TB_BINARY $instance:/home/YOURUSER/ --zone=$ZONE --project=$PROJECT
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            sudo mv /home/YOURUSER/$TB_BINARY /usr/local/bin/
            sudo chmod +x /usr/local/bin/$TB_BINARY
        "
    done
}

# Setup RAM Disk on VMs
setup_ramdisk() {
    echo "Setting up RAM disk on VMs..."
    for instance in "${INSTANCE_NAMES[@]}"; do
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            # Create mount point
            sudo mkdir -p $RAM_DISK_MOUNT_PATH
            
            # Create RAM disk
            sudo mount -t tmpfs -o size=$RAM_DISK_SIZE tmpfs $RAM_DISK_MOUNT_PATH
            
            # Create TigerBeetle directory
            mkdir -p $RAM_DISK_MOUNT_PATH/tigerbeetle
            echo 'RAM disk ready at $RAM_DISK_MOUNT_PATH'
        "
    done
}

# Stop existing processes
stop_existing_processes() {
    echo "Stopping existing processes..."
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            pkill -f 'tigerbeetle start' 2>/dev/null || true
            sleep 2
        " &
    done
    wait
}

# Format replicas on RAM disk
format_replicas() {
    echo "Formatting replicas..."
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            rm -f $RAM_DISK_MOUNT_PATH/tigerbeetle/*.tigerbeetle
            tigerbeetle format --cluster=$CLUSTER_ID --replica-count=$REPLICA_COUNT --replica=$i $RAM_DISK_MOUNT_PATH/tigerbeetle/replica_$i.tigerbeetle
        " &
    done
    wait
}

# Start replicas from RAM disk
start_replicas() {
    echo "Starting replicas..."
    local addresses=""
    for ip in "${INSTANCE_IPS[@]}"; do
        addresses="${addresses},$ip:$TB_PORT"
    done
    addresses="${addresses:1}"
    
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            nohup tigerbeetle start --addresses=$addresses --cache-grid=$GRID_CACHE_SIZE $RAM_DISK_MOUNT_PATH/tigerbeetle/replica_$i.tigerbeetle > $RAM_DISK_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.log 2>&1 &
            echo \$! > $RAM_DISK_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid
        " &
    done
    wait
    
    sleep 20
}

# Run benchmark
run_benchmark() {
    echo "Running benchmark..."
    
    local benchmark_addresses=""
    for ip in "${INSTANCE_IPS[@]}"; do
        benchmark_addresses="${benchmark_addresses},$ip:$TB_PORT"
    done
    benchmark_addresses="${benchmark_addresses:1}"
    
    echo "TigerBeetle RAM Disk Benchmark" > "$OUTPUT_FILE"
    echo "Storage: 64G RAM Disk at $RAM_DISK_MOUNT_PATH" >> "$OUTPUT_FILE"
    echo "Timestamp: $(date)" >> "$OUTPUT_FILE"
    echo "" >> "$OUTPUT_FILE"
    
    sleep 10
    
    local result
    result=$(gcloud compute ssh tigerbeetle-0-n4 --zone=$ZONE --project=$PROJECT --command="
        cd $RAM_DISK_MOUNT_PATH/tigerbeetle
        tigerbeetle benchmark \
            --addresses='$benchmark_addresses' \
            --clients=$BENCHMARK_CLIENTS \
            --account-count=$ACCOUNT_COUNT \
            --transfer-count=$TRANSFER_COUNT \
            --account-distribution=$DISTRIBUTION \
            --account-count-hot=$HOT_ACCOUNT_NUMBER \
            --transfer-hot-percent=$HOT_TRANSFER_PERCENTAGE \
            --seed=$SEED 
    " 2>&1)
    
    echo "$result"
    
    {
        echo "$result" | awk '/batches in/ {p=1} p; /query latency p100/ {print; exit}' | grep -v warning
        echo ""
    } >> "$OUTPUT_FILE"
    
    echo "Results saved to $OUTPUT_FILE"
}

# Stop replicas
stop_replicas() {
    echo "Stopping replicas..."
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            pkill -f 'tigerbeetle start' 2>/dev/null || true
        " &
    done
    wait
}

# Show status
show_status() {
    echo "=== Cluster Status ==="
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        local ip="${INSTANCE_IPS[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            echo -n \"  $instance: \"
            if pgrep -f 'tigerbeetle start' > /dev/null; then
                echo \"RUNNING ($ip:$TB_PORT)\"
                echo \"    Storage: RAM Disk at $RAM_DISK_MOUNT_PATH\"
            else
                echo \"STOPPED\"
            fi
        "
    done
}

# Main execution
main() {
    echo "TigerBeetle 3-Node Cluster with 64G RAM Disk"
    
    build_tigerbeetle
    deploy_to_vms
    setup_ramdisk
    
    stop_existing_processes
    format_replicas
    start_replicas
    show_status
    
    echo "Starting benchmark..."
    run_benchmark
    
    echo "Benchmark completed!"
    echo "RAM Disk storage active at $RAM_DISK_MOUNT_PATH on each node"
    
    while true; do
        sleep 1
    done
}

trap 'echo ""; echo "Stopping cluster..."; stop_replicas; echo "Done!"; exit 0' SIGINT SIGTERM

main