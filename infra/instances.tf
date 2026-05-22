# Query latest Ubuntu 22.04 LTS AMI
data "aws_ami" "ubuntu" {
  most_recent = true
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
  owners = ["099720109477"] # Canonical
}

# Auto-generate local SSH Private Key for zero-dependency deployment
resource "tls_private_key" "deployer_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# Register the generated public key with AWS
resource "aws_key_pair" "generated_key" {
  key_name   = "alchemyst-inference-deployer-key"
  public_key = tls_private_key.deployer_key.public_key_openssh
}

# Gateway / Engine Node (Public Subnet)
resource "aws_instance" "gateway" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public_subnet.id
  vpc_security_group_ids      = [aws_security_group.gateway_sg.id]
  key_name                    = aws_key_pair.generated_key.key_name
  associate_public_ip_address = true

  user_data = <<-EOF
              #!/bin/bash
              set -ex

              # 1. Update packages and install prerequisites
              apt-get update -y
              apt-get install -y git curl build-essential

              # 2. Install iii engine globally
              curl -fsSL https://install.iii.dev/iii/main/install.sh | sh

              # 3. Create engine directory structure
              mkdir -p /etc/iii
              mkdir -p /var/lib/iii/data

              # 4. Write config.yaml
              cat << 'ENGINE_CFG' > /etc/iii/config.yaml
              workers:
                - name: iii-worker-manager
                  config:
                    host: 0.0.0.0
                    port: 49134

                - name: iii-state
                  config:
                    adapter:
                      name: kv
                      config:
                        store_method: file_based
                        file_path: /var/lib/iii/data/state_store.db

                - name: iii-http
                  config:
                    host: 0.0.0.0
                    port: 3111
                    default_timeout: 30000

                - name: iii-observability
                  config:
                    enabled: true
                    service_name: iii
                    exporter: memory
                    memory_max_spans: 10000
                    metrics_enabled: true
                    metrics_exporter: memory
                    logs_enabled: true
                    logs_exporter: memory
                    logs_console_output: true
                    sampling_ratio: 1.0

                - name: iii-queue
                  config:
                    adapter:
                      name: builtin
              ENGINE_CFG

              # 5. Create systemd service for the Engine
              cat << 'SYSTEMD' > /etc/systemd/system/iii-engine.service
              [Unit]
              Description=iii Engine Routing Hub
              After=network.target

              [Service]
              ExecStart=/usr/local/bin/iii --config /etc/iii/config.yaml
              WorkingDirectory=/var/lib/iii
              Restart=always
              RestartSec=5
              StandardOutput=journal
              StandardError=journal

              [Install]
              WantedBy=multi-user.target
              SYSTEMD

              # 6. Enable and start Engine service
              systemctl daemon-reload
              systemctl enable iii-engine
              systemctl start iii-engine
              EOF

  tags = {
    Name = "alchemyst-gateway"
  }
}

# TypeScript Caller Worker Node (Private Subnet)
resource "aws_instance" "ts_worker" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.private_subnet.id
  vpc_security_group_ids = [aws_security_group.worker_sg.id]
  key_name               = aws_key_pair.generated_key.key_name

  # Wait for NAT gateway to be active so we can run updates/npm install
  depends_on = [aws_nat_gateway.nat_gw]

  user_data = <<-EOF
              #!/bin/bash
              set -ex

              # 1. Update packages and install Node.js 22 LTS
              apt-get update -y
              curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
              apt-get install -y nodejs git build-essential

              # 2. Build directories
              mkdir -p /opt/quickstart/workers/caller-worker/src

              # 3. Write package.json
              cat << 'PKG' > /opt/quickstart/workers/caller-worker/package.json
              ${file("${path.module}/../workers/caller-worker/package.json")}
              PKG

              # 4. Write tsconfig.json
              cat << 'TSCONFIG' > /opt/quickstart/workers/caller-worker/tsconfig.json
              ${file("${path.module}/../workers/caller-worker/tsconfig.json")}
              TSCONFIG

              # 5. Write iii.worker.yaml
              cat << 'META' > /opt/quickstart/workers/caller-worker/iii.worker.yaml
              ${file("${path.module}/../workers/caller-worker/iii.worker.yaml")}
              META

              # 6. Write TypeScript Worker code
              cat << 'TSCODE' > /opt/quickstart/workers/caller-worker/src/worker.ts
              ${file("${path.module}/../workers/caller-worker/src/worker.ts")}
              TSCODE

              # 7. Install dependencies
              cd /opt/quickstart/workers/caller-worker
              npm install

              # 8. Create systemd service for TypeScript Worker
              cat << 'SYSTEMD' > /etc/systemd/system/caller-worker.service
              [Unit]
              Description=iii TypeScript Caller Worker
              After=network.target

              [Service]
              Environment=III_URL=ws://${aws_instance.gateway.private_ip}:49134
              ExecStart=/usr/bin/npm run dev
              WorkingDirectory=/opt/quickstart/workers/caller-worker
              Restart=always
              RestartSec=5
              StandardOutput=journal
              StandardError=journal

              [Install]
              WantedBy=multi-user.target
              SYSTEMD

              # 9. Enable and start Caller service
              systemctl daemon-reload
              systemctl enable caller-worker
              systemctl start caller-worker
              EOF

  tags = {
    Name = "alchemyst-ts-worker"
  }
}

# Python Math Worker Node (Private Subnet)
resource "aws_instance" "python_worker" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.private_subnet.id
  vpc_security_group_ids = [aws_security_group.worker_sg.id]
  key_name               = aws_key_pair.generated_key.key_name

  # Wait for NAT gateway to be active so we can run updates/pip install
  depends_on = [aws_nat_gateway.nat_gw]

  user_data = <<-EOF
              #!/bin/bash
              set -ex

              # 1. Update packages and install Python3 & venv
              apt-get update -y
              apt-get install -y python3 python3-pip python3-venv git build-essential

              # 2. Build directories
              mkdir -p /opt/quickstart/workers/math-worker

              # 3. Write requirements.txt
              cat << 'REQ' > /opt/quickstart/workers/math-worker/requirements.txt
              ${file("${path.module}/../workers/math-worker/requirements.txt")}
              REQ

              # 4. Write iii.worker.yaml
              cat << 'META' > /opt/quickstart/workers/math-worker/iii.worker.yaml
              ${file("${path.module}/../workers/math-worker/iii.worker.yaml")}
              META

              # 5. Write Python Worker code
              cat << 'PYCODE' > /opt/quickstart/workers/math-worker/math_worker.py
              ${file("${path.module}/../workers/math-worker/math_worker.py")}
              PYCODE

              # 6. Create virtual environment and install packages
              cd /opt/quickstart/workers/math-worker
              python3 -m venv venv
              ./venv/bin/pip install --upgrade pip
              ./venv/bin/pip install -r requirements.txt

              # 7. Create systemd service for Python Worker
              cat << 'SYSTEMD' > /etc/systemd/system/math-worker.service
              [Unit]
              Description=iii Python Math Worker
              After=network.target

              [Service]
              Environment=III_URL=ws://${aws_instance.gateway.private_ip}:49134
              ExecStart=/opt/quickstart/workers/math-worker/venv/bin/python math_worker.py
              WorkingDirectory=/opt/quickstart/workers/math-worker
              Restart=always
              RestartSec=5
              StandardOutput=journal
              StandardError=journal

              [Install]
              WantedBy=multi-user.target
              SYSTEMD

              # 8. Enable and start Worker service
              systemctl daemon-reload
              systemctl enable math-worker
              systemctl start math-worker
              EOF

  tags = {
    Name = "alchemyst-python-worker"
  }
}
