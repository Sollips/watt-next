module "vpc" {
  #checkov:skip=CKV_TF_1:Registry module pinned to an exact version (the lock file does not cover modules); review with Renovate
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  name = "watt-next-lab"
  cidr = "10.20.0.0/16"
  azs  = ["eu-west-3a", "eu-west-3b"] # EKS requires 2 AZs

  public_subnets          = ["10.20.1.0/24", "10.20.2.0/24"]
  map_public_ip_on_launch = true  # nodes need a public IP to reach ECR and the API
  enable_nat_gateway      = false # SIMPLIFICATION (cost): in production, nodes go in private subnets behind NAT
}

module "eks" {
  #checkov:skip=CKV_TF_1:Registry module pinned to an exact version (the lock file does not cover modules); review with Renovate
  source  = "terraform-aws-modules/eks/aws"
  version = "21.30.2"

  name               = "watt-next-lab"
  kubernetes_version = "1.36" # check: aws eks describe-cluster-versions --region eu-west-3

  endpoint_public_access       = true
  endpoint_public_access_cidrs = [var.my_ip_cidr] # the API answers only your IP

  enable_cluster_creator_admin_permissions = true # your SSO role becomes cluster admin (EKS access entry)

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.public_subnets

  addons = {
    vpc-cni    = { before_compute = true } # networking must exist before the nodes join
    kube-proxy = {}
    coredns    = {}
  }

  eks_managed_node_groups = {
    default = {
      instance_types = ["t3.medium"] # x86, matches the image built on your PC
      min_size       = 1
      max_size       = 2
      desired_size   = 1
    }
  }
}

resource "aws_ecr_repository" "best_window" {
  name                 = "watt-next/best-window"
  image_tag_mutability = "IMMUTABLE" # a tag can never be overwritten: 0.2.0 stays 0.2.0
  force_delete         = true        # lab only: lets destroy remove a repo that still holds images
  image_scanning_configuration {
    scan_on_push = true
  }
  encryption_configuration {
    encryption_type = "KMS" # AWS-managed key aws/ecr: no monthly key fee
  }
}
