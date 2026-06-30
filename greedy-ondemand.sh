#!/bin/bash

cat << 'EOF'
================================================================================
                   Google Cloud Greedy On-Demand VM Creator           
================================================================================
 This script greedily acquires Google Compute Engine on-demand VM capacity by  
 attempting to create instances one by one in a retry loop until the target     
 count is reached. Ideal for high-demand machine types (e.g., GPUs).            
================================================================================

EOF

# Determine default values from environment variables or active gcloud config
DEFAULT_PROJECT="${PROJECT:-}"
if [[ "$DEFAULT_PROJECT" == "<Project Name>" || -z "$DEFAULT_PROJECT" ]]; then
  DEFAULT_PROJECT="$(gcloud config get-value project 2>/dev/null | grep -v '^Your active configuration')"
fi

DEFAULT_ZONE="${ZONE:-}"
if [[ "$DEFAULT_ZONE" == "<Zone>" || -z "$DEFAULT_ZONE" ]]; then
  DEFAULT_ZONE="$(gcloud config get-value compute/zone 2>/dev/null | grep -v '^Your active configuration')"
fi

DEFAULT_MACHINE_TYPE="${MACHINE_TYPE:-}"
if [[ "$DEFAULT_MACHINE_TYPE" == *"<"* ]]; then
  DEFAULT_MACHINE_TYPE=""
fi

# 1. Project
if [ -n "$DEFAULT_PROJECT" ]; then
  read -p "Project Name [$DEFAULT_PROJECT]: " PROJECT_INPUT
  PROJECT="${PROJECT_INPUT:-$DEFAULT_PROJECT}"
else
  while [ -z "${PROJECT:-}" ]; do
    read -p "Project Name: " PROJECT
  done
fi

# 2. Zone
if [ -n "$DEFAULT_ZONE" ]; then
  read -p "Zone [$DEFAULT_ZONE]: " ZONE_INPUT
  ZONE="${ZONE_INPUT:-$DEFAULT_ZONE}"
else
  while [ -z "${ZONE:-}" ]; do
    read -p "Zone: " ZONE
  done
fi

# 3. Instance Name Prefix
while true; do
  read -p "Instance Name Prefix (must match regex '^[a-z]([-a-z0-9]{0,55}[a-z0-9])?$'): " INSTANCE_PREFIX
  if [[ "$INSTANCE_PREFIX" =~ ^[a-z]([-a-z0-9]{0,55}[a-z0-9])?$ ]]; then
    break
  fi
  echo "Error: Instance prefix must start with a lowercase letter, contain only lowercase letters, digits, and hyphens, end with a letter or digit, and be at most 57 characters long (to allow suffix numbers)." >&2
done

# 4. Machine Type
if [ -n "$DEFAULT_MACHINE_TYPE" ]; then
  read -p "Machine Type [$DEFAULT_MACHINE_TYPE]: " MACHINE_INPUT
  MACHINE_TYPE="${MACHINE_INPUT:-$DEFAULT_MACHINE_TYPE}"
else
  while [ -z "${MACHINE_TYPE:-}" ]; do
    read -p "Machine Type (e.g. e2-standard-4 or g4-standard-48): " MACHINE_TYPE
  done
fi

# 5. Target Count
DEFAULT_TARGET_COUNT="${TARGET_COUNT:-1}"
read -p "Number of VMs to create [$DEFAULT_TARGET_COUNT]: " TARGET_INPUT
TARGET_COUNT="${TARGET_INPUT:-$DEFAULT_TARGET_COUNT}"
while ! [[ "$TARGET_COUNT" =~ ^[0-9]+$ ]] || [ "$TARGET_COUNT" -le 0 ]; do
  echo "Please enter a positive integer." >&2
  read -p "Number of VMs to create: " TARGET_COUNT
done

# 6. OS Image & Boot Disk Options
DEFAULT_IMAGE_FAMILY="${IMAGE_FAMILY:-debian-12}"
read -p "Image Family [$DEFAULT_IMAGE_FAMILY]: " IMAGE_INPUT
IMAGE_FAMILY="${IMAGE_INPUT:-$DEFAULT_IMAGE_FAMILY}"

DEFAULT_IMAGE_PROJECT="${IMAGE_PROJECT:-debian-cloud}"
read -p "Image Project [$DEFAULT_IMAGE_PROJECT]: " PROJECT_IMG_INPUT
IMAGE_PROJECT="${PROJECT_IMG_INPUT:-$DEFAULT_IMAGE_PROJECT}"

DEFAULT_DISK_SIZE="${BOOT_DISK_SIZE:-50GB}"
read -p "Boot Disk Size [$DEFAULT_DISK_SIZE]: " DISK_INPUT
BOOT_DISK_SIZE="${DISK_INPUT:-$DEFAULT_DISK_SIZE}"

DEFAULT_DISK_TYPE="${BOOT_DISK_TYPE:-pd-balanced}"
read -p "Boot Disk Type (pd-standard, pd-balanced, pd-ssd) [$DEFAULT_DISK_TYPE]: " TYPE_INPUT
BOOT_DISK_TYPE="${TYPE_INPUT:-$DEFAULT_DISK_TYPE}"

# 7. Subnet / Network (Optional)
read -p "Subnet (leave blank for default VPC network): " SUBNET
NETWORK_FLAGS=()
if [ -n "$SUBNET" ]; then
  NETWORK_FLAGS=("--subnet=$SUBNET")
fi

# Auto-detect maintenance policy based on machine type (GPUs require TERMINATE)
MAINT_FLAGS=()
if [[ "$MACHINE_TYPE" =~ ^(g2-|g4-|a2-|a3-) ]]; then
  MAINT_FLAGS=("--maintenance-policy=TERMINATE")
fi

echo ""
echo "Starting greedy on-demand VM creation for prefix '$INSTANCE_PREFIX' ($MACHINE_TYPE, target: $TARGET_COUNT)..."

for ((i=1; i<=TARGET_COUNT; i++)); do
  VM_NAME="${INSTANCE_PREFIX}-${i}"

  # Check if VM already exists
  if gcloud compute instances describe "$VM_NAME" \
    --project="$PROJECT" \
    --zone="$ZONE" &>/dev/null; then
    echo "VM instance $VM_NAME already exists. Skipping."
    continue
  fi

  # Enter retry loop to greedily create this VM instance
  while true; do
    echo "Attempting to create VM instance $VM_NAME..."
    create_output=$(gcloud compute instances create "$VM_NAME" \
      --project="$PROJECT" \
      --zone="$ZONE" \
      --machine-type="$MACHINE_TYPE" \
      --image-family="$IMAGE_FAMILY" \
      --image-project="$IMAGE_PROJECT" \
      --boot-disk-size="$BOOT_DISK_SIZE" \
      --boot-disk-type="$BOOT_DISK_TYPE" \
      "${NETWORK_FLAGS[@]}" \
      "${MAINT_FLAGS[@]}" \
      2>&1)

    status=$?
    if [ $status -eq 0 ]; then
      echo "$create_output"
      echo "Successfully created VM instance $VM_NAME!"
      break
    else
      echo "$create_output" >&2
      # Check if error is fatal configuration / permission issue vs capacity stockout
      if echo "$create_output" | grep -q -i "permission\|unauthorized\|invalid\|not found\|already exists"; then
        echo "Fatal error or unrecoverable issue creating $VM_NAME. Aborting loop." >&2
        exit 1
      fi

      echo "Retrying creation for $VM_NAME in 5 seconds..."
      sleep 5
    fi
  done
done

echo ""
echo "Successfully created/verified all $TARGET_COUNT on-demand VM instances under prefix '$INSTANCE_PREFIX'!"
