# capacity_tools
Capacity Tooling for Google Cloud

---

## Tools

### `greedy-reservations.sh`
**Google Cloud Greedy Reservation Creator**

Acquires Google Compute Engine VM capacity in constrained zones by greedily reserving instances one node at a time until a target node count is reached. This is especially useful for high-demand machine types (e.g., GPUs, specialized compute) where bulk reservation creation requests might fail due to stockouts (`ZONE_RESOURCE_POOL_EXHAUSTED`).

#### Features
- **Interactive Startup**: Prompts for required parameters while automatically detecting default project and zone values from your active `gcloud` configuration or existing environment variables.
- **Resource Naming Validation**: Validates reservation names against Google Cloud resource naming rules prior to executing API calls.
- **Local & Shared Reservation Support**: Supports both single-project (`local`) and multi-project (`shared`) reservations.
- **Greedy Acquisition Loop**: Creates the reservation with 1 VM initially and continuously retries scaling up by 1 node at a time until the target node count is met.

#### Usage

Run interactively:
```bash
./greedy-reservations.sh
```

Or pre-populate defaults via environment variables:
```bash
PROJECT="my-project-id" \
ZONE="us-central1-b" \
MACHINE_TYPE="g4-standard-48" \
./greedy-reservations.sh
```
