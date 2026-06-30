#!/bin/bash

cat << 'EOF'
================================================================================
                   Google Cloud Greedy Reservation Creator           
================================================================================
 This script  acquires Google Compute Engine capacity by creating a     
 reservation with 1 VM and continuously attempting to resize up 1 node at a     
 time until the target count is reached. Ideal for high-demand machine types.   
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

# 3. Reservation Name
while true; do
  read -p "Reservation Name (must match regex '^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$'): " RES_NAME
  if [[ "$RES_NAME" =~ ^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$ ]]; then
    break
  fi
  echo "Error: Reservation name must match regex '(?:[a-z](?:[-a-z0-9]{0,61}[a-z0-9])?)' (lowercase letters, digits, and hyphens, up to 63 chars)." >&2
done

# 4. Machine Type
if [ -n "$DEFAULT_MACHINE_TYPE" ]; then
  read -p "Machine Type [$DEFAULT_MACHINE_TYPE]: " MACHINE_INPUT
  MACHINE_TYPE="${MACHINE_INPUT:-$DEFAULT_MACHINE_TYPE}"
else
  while [ -z "${MACHINE_TYPE:-}" ]; do
    read -p "Machine Type (e.g. e2-standard-4): " MACHINE_TYPE
  done
fi

# 5. Target Count
while [ -z "${TARGET_COUNT:-}" ] || ! [[ "$TARGET_COUNT" =~ ^[0-9]+$ ]]; do
  read -p "Number of Nodes: " TARGET_COUNT
done

# 6. Shared vs Local Reservations
read -p "Use shared or local reservations? [local/shared] (default: local): " RES_TYPE
RES_TYPE="${RES_TYPE:-local}"

SHARE_FLAGS=()
case "$RES_TYPE" in
  [sS]*)
    while [ -z "${SHARED_PROJECTS:-}" ]; do
      read -p "Enter shared projects (comma-separated project IDs): " SHARED_PROJECTS
    done
    SHARE_FLAGS=("--share-setting=projects" "--share-with=$SHARED_PROJECTS")
    ;;
  *)
    SHARE_FLAGS=("--share-setting=local")
    ;;
esac


echo "Starting greedy reservation creation for $RES_NAME ($MACHINE_TYPE, target: $TARGET_COUNT)..."

# Step 1: Check if reservation already exists
current_count=$(gcloud compute reservations describe "$RES_NAME" \
  --project="$PROJECT" \
  --zone="$ZONE" \
  --format="value(specificReservation.count)" 2>/dev/null)

start_resize_at=2

if [ $? -eq 0 ] && [ ! -z "$current_count" ]; then
  echo "Reservation $RES_NAME already exists with count $current_count."
  if [ "$current_count" -ge "$TARGET_COUNT" ]; then
    echo "Reservation already meets or exceeds target count of $TARGET_COUNT. Skipping."
    exit 0
  fi
  start_resize_at=$((current_count + 1))
else
  # Create reservation with count 1
  while true; do
    echo "Creating reservation $RES_NAME with count 1..."
    gcloud compute reservations create "$RES_NAME" \
      --project="$PROJECT" \
      --zone="$ZONE" \
      --vm-count=1 \
      --machine-type="$MACHINE_TYPE" \
      --require-specific-reservation \
      "${SHARE_FLAGS[@]}" \
      --description="Reservation for GHES nodes in $ZONE with machine type $MACHINE_TYPE"

    if [ $? -eq 0 ]; then
      echo "Successfully created reservation with count 1."
      break
    else
      echo "Failed to create reservation with count 1. Retrying in 1 second..."
      sleep 1
    fi
  done
fi

# Step 2: Greedily increase count
for ((i=start_resize_at; i<=TARGET_COUNT; i++)); do
  echo "Attempting to resize reservation to $i..."
  gcloud compute reservations update "$RES_NAME" \
    --project="$PROJECT" \
    --zone="$ZONE" \
    --vm-count="$i"

  if [ $? -ne 0 ]; then
    echo "Failed to resize to $i. Will retry in 1 second..."
    sleep 1
    # Decrement i to retry this count
    ((i--))
  else
    echo "Successfully resized to $i"
  fi
done

echo "Reached target count of $TARGET_COUNT for $RES_NAME!"