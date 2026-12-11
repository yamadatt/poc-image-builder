output "image_pipeline_arn" {
  description = "イメージパイプラインの ARN。aws imagebuilder start-image-pipeline-execution に渡す。"
  value       = module.image_pipeline.image_pipeline_arn
}

output "component_arn" {
  description = "ベースラインコンポーネントの ARN。"
  value       = module.image_pipeline.component_arn
}

output "image_recipe_arn" {
  description = "イメージレシピの ARN。"
  value       = module.image_pipeline.image_recipe_arn
}
