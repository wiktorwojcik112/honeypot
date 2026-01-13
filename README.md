# Auto-Honeypot

This project automatically deploys and configures a honeypot (Glastopf + Cowrie) to Google Cloud on a free VM (within allowed limits). It's written using Terraform and Ansible.

- **Glastopf** - HTTP honeypot
- **Cowrie** - SSH honeypot

## Prerequisites

1. **Google Cloud SDK** - Install and authenticate: `gcloud auth application-default login`
2. **HashiCorp Terraform** (or OpenTofu, but untested)
3. **Ansible**
4. **SSH key pair** - Generate one if you don't have it: `ssh-keygen -t rsa -b 4096`

## Usage

### Option 1: Automated Deployment (Recommended)

Use the provided `deploy.sh` script for automatic deployment:

```bash
./deploy.sh
```

The script will:
1. Prompt for required inputs (project ID, SSH public key path)
2. Initialize and apply Terraform configuration
3. Extract the VM IP address
4. Update the Ansible inventory
5. Configure the VM with honeypot software

### Option 2: Manual Deployment

#### Step 1: Deploy Infrastructure with Terraform

```bash
cd terraform
terraform init
terraform apply
```

**Required Terraform variables:**
- `project_id` - Your Google Cloud project ID
- `ssh_pub_key_file` - Path to your SSH public key (e.g., `~/.ssh/id_rsa.pub`)
- `ssh_user` - SSH username (default: "ubuntu")

Take note of the VM's public IP address displayed after terraform apply completes.

#### Step 2: Configure VM with Ansible

Add the VM IP to the inventory file:

```bash
cd ../ansible
echo "<VM_IP>" >> inventory.ini
```

Add the VM to your known hosts:

```bash
ssh-keyscan -H <VM_IP> >> ~/.ssh/known_hosts
```

Run the Ansible playbook:

```bash
ansible-playbook -i inventory.ini -u <ssh_user> --ssh-extra-args='-p 22222' --private-key=<path-to-private-key> setup_honeypot.yml
```

## How It Works

### Infrastructure (Terraform)

The Terraform configuration creates:

1. **VPC Network** - Custom network named "honeypot-network"
2. **Subnet** - 10.0.1.0/24 in us-west1 region
3. **Firewall Rules** - Opens necessary ports:
   - **22** - Management SSH access
   - **80** - HTTP for Glastopf honeypot
   - **22222** - SSH honeypot (Cowrie)
4. **Compute Instance** - e2-micro VM with Ubuntu 22.04 LTS
   - 30GB boot disk
   - Custom SSH configuration (port 22222)
   - Docker pre-installed via startup script

### Configuration (Ansible)

The Ansible playbook installs and configures:

1. **System Updates** - Updates packages and installs dependencies
2. **Firewall** - Configures UFW with proper rules
3. **Cowrie SSH Honeypot**
   - Creates dedicated `cowrie` user
   - Installs from source in `/opt/cowrie/src`
   - Configures to listen on port 22222
   - Sets up systemd service for automatic startup
4. **Glastopf HTTP Honeypot**
   - Deploys via Docker Compose
   - Configures to listen on port 80
   - Persists data to local volume

## Accessing Honeypot Data

### Cowrie (SSH Honeypot)
- **Logs**: `/opt/cowrie/var/log/cowrie/cowrie.json`
- **Service**: `systemctl status cowrie`

### Glastopf (HTTP Honeypot)
- **Logs**: Check Docker logs: `docker logs glastopf`
- **Data**: Stored in `/opt/glastopf/glastopf-data`

## Security Considerations

- The honeypot is designed to be publicly accessible
- All traffic is logged for analysis
- SSH management access is on port 22222 (customized from default 22)
- Consider using a VPN for additional management security

## Troubleshooting

### Common Issues

1. **Terraform fails with permission errors**
   - Ensure you have the necessary Google Cloud permissions
   - Run `gcloud auth application-default login`

2. **Ansible SSH connection fails**
   - Verify the VM IP is correct
   - Check your private key path
   - Ensure the VM has fully started (wait 2-3 minutes after terraform apply)

3. **Services not starting**
   - Check systemd status: `systemctl status cowrie`
   - Check Docker status: `systemctl status docker`
   - Review logs in `/var/log/`

### Cleanup

To destroy all resources:

```bash
cd terraform
terraform destroy
```

## Note on State Management

Terraform manages state in a `terraform.tfstate` file. For production deployments:

1. Store the state file securely (e.g., Terraform Cloud, GCS backend)
2. Never commit the state file to version control
3. Backup the state file regularly

## Free Tier Considerations

This configuration is designed to work within Google Cloud's free tier:

- **e2-micro instance** - Free tier eligible in us-west1 region
- **30GB storage** - Within free tier limits
- **Network egress** - Monitor to avoid exceeding free tier limits