# --- Alarme de taxa de erros 5xx do CloudFront --------------------------------
#
# As métricas do CloudFront só são publicadas em us-east-1 (dimensão
# Region=Global). O argumento "region" por recurso do provider AWS 6.x cria o
# alarme e o tópico lá, qualquer que seja a região do provider. Ver ADR 0005.

locals {
  metrics_region   = "us-east-1"
  create_5xx_alarm = var.create_cdn && var.create_5xx_alarm
  create_topic     = local.create_5xx_alarm && var.alarm_email != null

  alarm_actions = concat(
    local.create_topic ? [aws_sns_topic.alarms[0].arn] : [],
    var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn],
  )
}

resource "aws_sns_topic" "alarms" {
  # Com a chave gerenciada alias/aws/sns o CloudWatch não consegue publicar
  # (a política dela não pode ser alterada); uma CMK custa US$ 1/mês.
  #checkov:skip=CKV_AWS_26:Alarme não carrega dado sensível; CMK custaria US$ 1/mês só para isso (ADR 0005).
  count = local.create_topic ? 1 : 0

  region = local.metrics_region
  name   = "${local.name_prefix}-alarmes"
  tags   = local.tags
}

resource "aws_sns_topic_subscription" "alarm_email" {
  count = local.create_topic ? 1 : 0

  region    = local.metrics_region
  topic_arn = aws_sns_topic.alarms[0].arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

resource "aws_cloudwatch_metric_alarm" "cloudfront_5xx" {
  count = local.create_5xx_alarm ? 1 : 0

  region            = local.metrics_region
  alarm_name        = "${local.name_prefix}-cloudfront-5xx"
  alarm_description = "Taxa de erros 5xx do CloudFront acima de ${var.alarm_5xx_threshold}% no site ${local.name_prefix}."

  namespace   = "AWS/CloudFront"
  metric_name = "5xxErrorRate"
  dimensions = {
    DistributionId = aws_cloudfront_distribution.this[0].id
    Region         = "Global"
  }

  statistic           = "Average"
  period              = 300
  evaluation_periods  = var.alarm_5xx_evaluation_periods
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.alarm_5xx_threshold
  treat_missing_data  = "notBreaching"

  alarm_actions = local.alarm_actions
  ok_actions    = local.alarm_actions

  tags = local.tags
}
