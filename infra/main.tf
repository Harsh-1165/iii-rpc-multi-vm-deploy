terraform {
  required_version = ">= 1.0.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# VPC Configuration
resource "aws_vpc" "inference_vpc" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name        = "alchemyst-inference-vpc"
    Environment = "production"
  }
}

# Internet Gateway for public facing traffic
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.inference_vpc.id

  tags = {
    Name = "alchemyst-inference-igw"
  }
}

# Public Subnet (Gateway VM / Engine)
resource "aws_subnet" "public_subnet" {
  vpc_id                  = aws_vpc.inference_vpc.id
  cidr_block              = var.public_subnet_cidr
  map_public_ip_on_launch = true
  availability_zone       = "${var.aws_region}a"

  tags = {
    Name = "alchemyst-inference-public-subnet"
  }
}

# Private Subnet (TypeScript and Python Workers)
resource "aws_subnet" "private_subnet" {
  vpc_id                  = aws_vpc.inference_vpc.id
  cidr_block              = var.private_subnet_cidr
  map_public_ip_on_launch = false
  availability_zone       = "${var.aws_region}a"

  tags = {
    Name = "alchemyst-inference-private-subnet"
  }
}

# Elastic IP for NAT Gateway
resource "aws_eip" "nat_eip" {
  domain     = "vpc"
  depends_on = [aws_internet_gateway.igw]

  tags = {
    Name = "alchemyst-nat-eip"
  }
}

# NAT Gateway for Outbound Private Subnet Traffic
resource "aws_nat_gateway" "nat_gw" {
  allocation_id = aws_eip.nat_eip.id
  subnet_id     = aws_subnet.public_subnet.id
  depends_on    = [aws_internet_gateway.igw]

  tags = {
    Name = "alchemyst-nat-gateway"
  }
}

# Route Table for Public Subnet (IGW)
resource "aws_route_table" "public_rt" {
  vpc_id = aws_vpc.inference_vpc.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name = "alchemyst-public-route-table"
  }
}

# Route Table for Private Subnet (NAT GW)
resource "aws_route_table" "private_rt" {
  vpc_id = aws_vpc.inference_vpc.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat_gw.id
  }

  tags = {
    Name = "alchemyst-private-route-table"
  }
}

# Route Table Associations
resource "aws_route_table_association" "public_assoc" {
  subnet_id      = aws_subnet.public_subnet.id
  route_table_id = aws_route_table.public_rt.id
}

resource "aws_route_table_association" "private_assoc" {
  subnet_id      = aws_subnet.private_subnet.id
  route_table_id = aws_route_table.private_rt.id
}
