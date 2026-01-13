#!/bin/bash

set -e

echo "=== Auto-Honeypot Deployment Script ==="
echo

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

check_prerequisites() {
    print_info "Checking prerequisites..."
    
    for cmd in terraform ansible gcloud ssh-keyscan; do
        if ! command -v $cmd &> /dev/null; then
            print_error "$cmd is not installed. Please install it first."
            exit 1
        fi
    done
    
    if ! gcloud auth list --filter=status:ACTIVE --format="value(account)" | head -1 | grep -q "@"; then
        print_error "Not logged into Google Cloud. Run: gcloud auth application-default login"
        exit 1
    fi
    
    print_success "All prerequisites checked"
}

get_user_input() {
    echo
    print_info "Please provide the following information:"
    
    read -p "Enter your Google Cloud project ID: " PROJECT_ID
    if [[ -z "$PROJECT_ID" ]]; then
        print_error "Project ID is required"
        exit 1
    fi
    
    DEFAULT_SSH_KEY="$HOME/.ssh/id_rsa.pub"
    read -p "Enter path to SSH public key [$DEFAULT_SSH_KEY]: " SSH_KEY_PATH
    SSH_KEY_PATH=${SSH_KEY_PATH:-$DEFAULT_SSH_KEY}
    
    if [[ ! -f "$SSH_KEY_PATH" ]]; then
        print_error "SSH public key not found at: $SSH_KEY_PATH"
        print_info "Generate one with: ssh-keygen -t rsa -b 4096"
        exit 1
    fi
    
    read -p "Enter SSH username [ubuntu]: " SSH_USER
    SSH_USER=${SSH_USER:-ubuntu}
    
    DEFAULT_PRIVATE_KEY="${SSH_KEY_PATH%.pub}"
    read -p "Enter path to SSH private key [$DEFAULT_PRIVATE_KEY]: " PRIVATE_KEY_PATH
    PRIVATE_KEY_PATH=${PRIVATE_KEY_PATH:-$DEFAULT_PRIVATE_KEY}
    
    if [[ ! -f "$PRIVATE_KEY_PATH" ]]; then
        print_error "SSH private key not found at: $PRIVATE_KEY_PATH"
        exit 1
    fi
    
    echo
    print_info "Configuration Summary:"
    echo "  Project ID: $PROJECT_ID"
    echo "  SSH Public Key: $SSH_KEY_PATH"
    echo "  SSH Username: $SSH_USER"
    echo "  SSH Private Key: $PRIVATE_KEY_PATH"
    echo
    
    read -p "Continue with this configuration? [y/N]: " CONFIRM
    if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
        print_info "Deployment cancelled"
        exit 0
    fi
}

deploy_infrastructure() {
    print_info "Deploying infrastructure with Terraform..."
    
    cd terraform
    
    if ! terraform init -input=false; then
        print_error "Terraform init failed"
        exit 1
    fi
    
    print_info "Applying Terraform configuration..."
    if ! terraform apply -input=false \
        -var="project_id=$PROJECT_ID" \
        -var="ssh_pub_key_file=$SSH_KEY_PATH" \
        -var="ssh_user=$SSH_USER" \
        -auto-approve; then
        print_error "Terraform apply failed"
        exit 1
    fi
    
    VM_IP=$(terraform output -raw vm_ip)
    if [[ -z "$VM_IP" ]]; then
        print_error "Failed to get VM IP from Terraform output"
        exit 1
    fi
    
    print_success "Infrastructure deployed successfully"
    print_info "VM IP: $VM_IP"
    
    cd ..
}

wait_for_vm() {
    print_info "Waiting for VM to become ready..."
    
    local max_attempts=30
    local attempt=1
    
    while [[ $attempt -le $max_attempts ]]; do
        if ssh -i "$PRIVATE_KEY_PATH" -o ConnectTimeout=10 -o StrictHostKeyChecking=no -p 22222 \
            "$SSH_USER@$VM_IP" "echo 'VM is ready'" &>/dev/null; then
            print_success "VM is ready for SSH connections"
            return 0
        fi
        
        print_info "Attempt $attempt/$max_attempts: VM not ready yet..."
        sleep 10
        ((attempt++))
    done
    
    print_error "VM did not become ready after $((max_attempts * 10)) seconds"
    exit 1
}

configure_vm() {
    print_info "Configuring VM with Ansible..."
    
    cd ansible
    
    echo "[all]" > inventory.ini
    echo "$VM_IP" >> inventory.ini
    
    print_info "Adding VM to known hosts..."
    ssh-keyscan -H "$VM_IP" >> ~/.ssh/known_hosts 2>/dev/null || true
    
    print_info "Running Ansible playbook..."
    if ! ansible-playbook -i inventory.ini \
        -u "$SSH_USER" \
        --ssh-extra-args='-p 22222 -o StrictHostKeyChecking=no' \
        --private-key="$PRIVATE_KEY_PATH" \
        setup_honeypot.yml; then
        print_error "Ansible playbook failed"
        exit 1
    fi
    
    print_success "VM configured successfully"
    cd ..
}

show_completion() {
    echo
    print_success "=== Honeypot Deployment Complete ==="
    echo
    print_info "Access Information:"
    echo "  VM IP: $VM_IP"
    echo "  Management SSH: ssh -i $PRIVATE_KEY_PATH -p 22222 $SSH_USER@$VM_IP"
    echo "  Cowrie Honeypot: ssh -p 22222 $VM_IP (honeypot, not management)"
    echo "  Glastopf Honeypot: http://$VM_IP"
    echo
    print_info "Honeypot Data Locations:"
    echo "  Cowrie logs: /opt/cowrie/var/log/cowrie/cowrie.json"
    echo "  Glastopf data: /opt/glastopf/glastopf-data"
    echo
    print_warning "Remember to monitor your free tier usage on Google Cloud!"
    echo "  To destroy resources: cd terraform && terraform destroy"
    echo
}

cleanup() {
    if [[ $? -ne 0 ]]; then
        print_error "Deployment failed. Check the error messages above."
    fi
}

trap cleanup EXIT

main() {
    check_prerequisites
    get_user_input
    deploy_infrastructure
    wait_for_vm
    configure_vm
    show_completion
}

main "$@"