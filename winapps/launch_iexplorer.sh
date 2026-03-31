#!/usr/bin/env bash
# working script
VM_NAME="RDPWindows"
VM_IMAGE="/var/lib/libvirt/images/win10.qcow2"
WINAPPS_CMD="/home/florin/.local/bin/winapps iexplorer %F"
LOCK_FILE="/tmp/rdpwindows_ie.lock"

RDP_PORT=3389
RDP_TIMEOUT=120

BOOT_WAIT=35
RESTORE_WAIT=20

############################################################
# Logging
############################################################

log() {
    echo -e "[INFO] $(date '+%H:%M:%S') - $1"
}

error_exit() {
    echo -e "[ERROR] $(date '+%H:%M:%S') - $1"
    exit 1
}

############################################################
# Warning message
############################################################

show_warning() {
    echo -e "\e[33m"
    echo "NU INCHIDE FEREASTRA CAT TIMP INTERNET EXPLORER ESTE DESCHIS"
    echo "***********ACEASTA FEREASTRA SE INCHIDE AUTOMAT*************"
    echo -e "\e[0m"
}

############################################################
# Single instance protection
############################################################

check_single_instance() {
    exec 200>"$LOCK_FILE"
    flock -n 200 || error_exit "Script already running."
}

############################################################
# Cleanup
############################################################

cleanup() {
    log "Cleanup complete."
}

trap cleanup EXIT

############################################################
# virsh connection
############################################################

check_virsh_connection() {

    log "Checking virsh system connection..."

    virsh -c qemu:///system list >/dev/null 2>&1 \
        || error_exit "Cannot connect to libvirt system instance."
}

############################################################
# Check VM disk
############################################################

check_vm_disk() {

    log "Checking VM disk..."

    [[ -f "$VM_IMAGE" ]] || error_exit "VM disk missing: $VM_IMAGE"
}

############################################################
# Get VM state
############################################################

get_vm_state() {

    virsh domstate "$VM_NAME" 2>/dev/null
}

############################################################
# Start VM
############################################################

start_vm() {

    log "Starting VM..."

    virsh start "$VM_NAME" || error_exit "Failed to start VM"
    log "Waiting for VM boot ($BOOT_WAIT sec)"
    sleep "$BOOT_WAIT"
}

############################################################
# Ensure VM running
############################################################

ensure_vm_running() {

    STATE=$(get_vm_state)
    log "VM state: $STATE"

    case "$STATE" in
        running)
            log "VM already running."
            ;;
        "shut off")
            start_vm
            ;;
        *)
            log "Unhandled state ($STATE). Attempting start."
            start_vm
            ;;
    esac
}

############################################################
# Detect VM IP
############################################################

get_vm_ip() {

    log "Detecting VM IP..."

    VM_IP=$(virsh domifaddr "$VM_NAME" --source agent 2>/dev/null \
        | awk '/ipv4/ {print $4}' | cut -d/ -f1 | head -n1)
    
    if [[ -z "$VM_IP" ]]; then
        VM_IP=$(virsh domifaddr "$VM_NAME" \
            | awk '/ipv4/ {print $4}' | cut -d/ -f1 | head -n1)
    fi

    [[ -n "$VM_IP" ]] || error_exit "Unable to detect VM IP"
    log "VM IP detected: $VM_IP"
}

############################################################
# Wait for RDP
############################################################

wait_for_rdp() {

    log "Waiting for RDP service..."
    START_TIME=$(date +%s)

    while true; do
        if nc -z "$VM_IP" "$RDP_PORT" >/dev/null 2>&1; then
            log "RDP reachable at $VM_IP:$RDP_PORT"
            break
        fi
        NOW=$(date +%s)
        ELAPSED=$((NOW - START_TIME))
        [[ $ELAPSED -ge $RDP_TIMEOUT ]] && \
            error_exit "RDP connection timeout"
        sleep 3
    done
}

############################################################
# Check WinApps usage
############################################################

check_winapps_usage() {

    log "Checking WinApps sessions..."

    if pgrep -f winapps >/dev/null; then
        error_exit "Another WinApps application is already running."
    fi

}

############################################################
# Launch Internet Explorer
############################################################

launch_iexplorer() {

    log "Launching Internet Explorer..."

    eval $WINAPPS_CMD &
    APP_PID=$!
    log "Waiting for Internet Explorer to close..."
    wait "$APP_PID"
    log "Internet Explorer closed."
}

############################################################
# Save VM
############################################################

save_vm() {

    log "Saving VM state..."

    virsh managedsave "$VM_NAME" \
        || error_exit "Failed to save VM"
    log "VM saved to $SAVE_IMAGE"
}

############################################################
# Close terminal
############################################################

close_terminal() {

    log "Closing terminal..."

    kill -TERM -$$
}

############################################################
# Main
############################################################

main() {

    show_warning
    check_single_instance
    check_virsh_connection
    check_vm_disk

    ensure_vm_running
    get_vm_ip
    wait_for_rdp

    check_winapps_usage
    launch_iexplorer
    save_vm
    log "Script finished."

    close_terminal
}

main
