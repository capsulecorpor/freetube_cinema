output "api_endpoint" {
  description = "Copy this URL into app/lib/services/catalog_service.dart"
  value       = "${aws_apigatewayv2_api.http_api.api_endpoint}/movies"
}