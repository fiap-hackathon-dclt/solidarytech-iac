# Bucket, região, lock e KMS chegam pelo -backend-config da esteira.
terraform {
  backend "s3" {
    key = "solidarytech/foundation.tfstate"
  }
}
