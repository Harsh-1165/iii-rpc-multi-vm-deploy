# Gateway Security Group (Public)
resource "aws_security_group" "gateway_sg" {
  name        = "alchemyst-gateway-security-group"
  description = "Controls traffic ingress and egress for the public-facing Gateway VM"
  vpc_id      = aws_vpc.inference_vpc.id

  # Allow Public API ingress (port 3111)
  ingress {
    description      = "JSON HTTP API Ingress"
    from_port        = 3111
    to_port          = 3111
    protocol         = "tcp"
    cidr_blocks      = ["0.0.0.0/0"]
    ipv6_cidr_blocks = ["::/0"]
  }

  # Allow SSH for admin management (port 22)
  ingress {
    description = "SSH Ingress for management"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_allowed_cidr]
  }

  # Allow worker WS connections (port 49134) ONLY from the internal private subnet
  ingress {
    description = "Worker WebSocket RPC Inbound"
    from_port   = 49134
    to_port     = 49134
    protocol    = "tcp"
    cidr_blocks = [var.private_subnet_cidr]
  }

  # Outbound rules (Anywhere)
  egress {
    from_port        = 0
    to_port          = 0
    protocol         = "-1"
    cidr_blocks      = ["0.0.0.0/0"]
    ipv6_cidr_blocks = ["::/0"]
  }

  tags = {
    Name = "alchemyst-gateway-sg"
  }
}

# Workers Security Group (Private)
resource "aws_security_group" "worker_sg" {
  name        = "alchemyst-worker-security-group"
  description = "No public entry. Access only from inside the VPC."
  vpc_id      = aws_vpc.inference_vpc.id

  # Allow SSH only from the Public Subnet (Gateway bastion/jump proxy)
  ingress {
    description = "SSH Inbound from public subnet"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.public_subnet_cidr]
  }

  # No public ingress.
  # Outbound rules (allowing connection back to Gateway and NAT gateway)
  egress {
    from_port        = 0
    to_port          = 0
    protocol         = "-1"
    cidr_blocks      = ["0.0.0.0/0"]
    ipv6_cidr_blocks = ["::/0"]
  }

  tags = {
    Name = "alchemyst-worker-sg"
  }
}
