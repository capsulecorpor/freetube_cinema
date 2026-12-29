variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "project_name" {
  type    = string
  default = "freetube-cinema"
}

variable "tmdb_api_key" {
  type      = string
  sensitive = true
}

variable "youtube_api_key" {
  type      = string
  sensitive = true
}