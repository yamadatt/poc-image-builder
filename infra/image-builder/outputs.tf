output "image_pipeline_arn" {
  description = "オンライン処理サーバ用イメージパイプラインの ARN。aws imagebuilder start-image-pipeline-execution に渡す。"
  value       = module.online_pipeline.image_pipeline_arn
}

output "component_arns" {
  description = "コンポーネントの ARN（コンポーネント名ごと）。"
  value       = { for name, component in aws_imagebuilder_component.this : name => component.arn }
}

output "image_recipe_arn" {
  description = "オンライン処理サーバ用イメージレシピの ARN。"
  value       = module.online_pipeline.image_recipe_arn
}
