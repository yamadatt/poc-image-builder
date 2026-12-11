output "image_pipeline_arn" {
  description = "イメージパイプラインの ARN。"
  value       = aws_imagebuilder_image_pipeline.this.arn
}

output "image_recipe_arn" {
  description = "イメージレシピの ARN。"
  value       = aws_imagebuilder_image_recipe.this.arn
}
