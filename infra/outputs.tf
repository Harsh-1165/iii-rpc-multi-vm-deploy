output "gateway_public_ip" {
  description = "The public IP address of the Gateway VM"
  value       = aws_instance.gateway.public_ip
}

output "gateway_private_ip" {
  description = "The private IP address of the Gateway VM"
  value       = aws_instance.gateway.private_ip
}

output "ts_worker_private_ip" {
  description = "The private IP address of the TypeScript Caller Worker VM"
  value       = aws_instance.ts_worker.private_ip
}

output "python_worker_private_ip" {
  description = "The private IP address of the Python Math Worker VM"
  value       = aws_instance.python_worker.private_ip
}

output "ssh_private_key_pem" {
  description = "The auto-generated SSH Private Key for accessing instances. Extract with: terraform output -raw ssh_private_key_pem > id_rsa && chmod 400 id_rsa"
  value       = tls_private_key.deployer_key.private_key_pem
  sensitive   = true
}

output "curl_test_command" {
  description = "The exact curl command to execute from your local machine to test the live API endpoint"
  value       = "curl -X POST http://${aws_instance.gateway.public_ip}:3111/math/add-two-numbers -H 'Content-Type: application/json' -d '{\"a\": 100, \"b\": 200}'"
}
