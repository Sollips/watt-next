output "cluster_name" {
  value = module.eks.cluster_name
}

output "ecr_repository_url" {
  value = aws_ecr_repository.best_window.repository_url   # contains your account ID: never paste it
}
