export type RiskDecision = 'ALLOW' | 'VERIFY' | 'FLAG';

export type NavTab =
  | 'overview'
  | 'simulator'
  | 'qr'
  | 'shield'
  | 'intel'
  | 'forum'
  | 'report1930'
  | 'transactions'
  | 'profiles'
  | 'models'
  | 'deploy'
  | 'feedback';

export interface FeatureContribution {
  feature: string;
  label: string;
  contribution: number;
  direction: 'risk' | 'safe';
}

export interface TransactionRecord {
  id: number;
  txn_ref: string;
  sender_upi: string;
  receiver_upi: string;
  amount: number;
  hour: number;
  new_beneficiary: boolean;
  txns_last_hour: number;
  device_changed: boolean;
  location_changed: boolean;
  device_id: string;
  location_region: string;
  merchant_category: string;
  receiver_account_age_days: number;
  receiver_txns_24h: number;
  receiver_unique_senders_24h: number;
  receiver_inflow_24h: number;
  ml_probability: number;
  pytorch_mlp_score?: number;
  tensorflow_autoencoder_score?: number;
  xgboost_gbdt_score?: number;
  anomaly_score: number;
  rule_score?: number;
  graph_mule_score?: number;
  mule_signal?: boolean;
  feature_contributions?: FeatureContribution[];
  risk_score: number;
  decision: RiskDecision;
  reasons: string;
  created_at: string;
}

export interface DashboardStats {
  total: number;
  flagged: number;
  verify: number;
  allowed: number;
  volume: number;
  avg_risk: number;
  fraud_rate: number;
  feedback_count: number;
  model_feedback_count: number;
  model_retrain_active: boolean;
  baseline_samples: number;
}

export interface FeedbackEntry {
  id: number;
  transaction_id: number;
  txn_ref: string;
  receiver_upi: string;
  amount: number;
  risk_score: number | null;
  decision: RiskDecision | null;
  confirmed_fraud: boolean;
  analyst_note: string;
  created_at: string;
}

export interface ReceiverProfileSummary {
  receiver_upi: string;
  simulated_txns: number;
  unique_senders: number;
  categories_seen: string[];
  total_inflow: number;
  high_risk_events: number;
  avg_risk_score: number;
  possible_mule_pattern: boolean;
}

export interface ReceiverProfileDetail {
  receiver_upi: string;
  simulated_txns: number;
  unique_senders: number;
  total_inflow: number;
  high_risk_events: number;
  possible_mule_pattern: boolean;
  avg_risk_score: number;
  latest_transactions: TransactionRecord[];
}

export interface MerchantProfileDetail {
  merchant_upi: string;
  simulated_txns: number;
  categories_seen: string[];
  unique_senders: number;
  total_inflow: number;
  high_risk_events: number;
}

export interface ModelRegistryItem {
  id: string;
  name: string;
  technology: string;
  category: string;
  architecture: string;
  weight: string;
  role: string;
  python_module: string;
  active: boolean;
}

export interface ModelRegistry {
  runtime: string;
  baseline_samples: number;
  feedback_count: number;
  retrain_active: boolean;
  models: ModelRegistryItem[];
  supporting_stack: Array<{ name: string; purpose: string }>;
}

export type CustomFeatureKey =
  | 'amount'
  | 'hour'
  | 'new_beneficiary'
  | 'txns_last_hour'
  | 'device_changed'
  | 'location_changed';

export interface CustomDecisionRule {
  feature: CustomFeatureKey;
  op: '>' | '>=' | '<' | '<=' | '==' | '!=';
  value: number;
  weight: number;
  label: string;
}

export type CustomModelSpec =
  | {
      name: string;
      framework: string;
      version: string;
      description: string;
      model_type: 'logistic_linear';
      blend_weight: number;
      decision_threshold: number;
      bias: number;
      weights: Record<CustomFeatureKey, number>;
      feature_means?: Record<CustomFeatureKey, number>;
      feature_stds?: Record<CustomFeatureKey, number>;
    }
  | {
      name: string;
      framework: string;
      version: string;
      description: string;
      model_type: 'decision_rules';
      blend_weight: number;
      decision_threshold: number;
      base_score: number;
      rules: CustomDecisionRule[];
    }
  | {
      name: string;
      framework: string;
      version: string;
      description: string;
      model_type: 'fastapi_remote';
      blend_weight: number;
      decision_threshold: number;
      endpoint_url: string;
      timeout_ms: number;
    };

export interface StoredCustomModel {
  spec: CustomModelSpec;
  active: boolean;
  attached_at: string;
  updated_at: string;
  inference_count: number;
  last_score: number | null;
  last_latency_ms: number | null;
}

export interface CustomModelTestResult {
  model_name: string;
  model_type: CustomModelSpec['model_type'];
  probability: number;
  score_100: number;
  decision: RiskDecision;
  latency_ms: number;
  matched_rules: string[];
  top_contributions?: FeatureContribution[];
}

export function formatINR(value: number | undefined | null): string {
  return '₹' + Number(value || 0).toLocaleString('en-IN', { maximumFractionDigits: 0 });
}

export function formatDateTime(iso: string): string {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return iso;
  return d.toLocaleString('en-IN', {
    day: '2-digit',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
  });
}

export function riskBarColor(score: number): string {
  if (score >= 70) return '#dc2626';
  if (score >= 30) return '#d97706';
  return '#16a34a';
}

export function decisionTextColor(decision: RiskDecision): string {
  if (decision === 'FLAG') return 'text-red-700';
  if (decision === 'VERIFY') return 'text-amber-700';
  return 'text-emerald-700';
}

export function decisionDotColor(decision: RiskDecision): string {
  if (decision === 'FLAG') return 'bg-red-600';
  if (decision === 'VERIFY') return 'bg-amber-500';
  return 'bg-emerald-600';
}

export type RiskTier = 'LOW' | 'MEDIUM' | 'HIGH';
export type InterventionAction = 'ALLOW_HANDOFF' | 'PAUSE_30S' | 'ESCROW_4H_BLOCK';
export type ReferrerSource = 'direct' | 'whatsapp' | 'sms' | 'browser' | 'email';
export type IntentMode = 'pay' | 'collect' | 'mandate';

export type ScamCategory =
  | 'Digital Arrest'
  | 'Fake Electricity Bill'
  | 'KYC Update'
  | 'Task Scam'
  | 'QR Phishing'
  | 'Rogue Mandate';

export const SCAM_CATEGORIES: ScamCategory[] = [
  'Digital Arrest',
  'Fake Electricity Bill',
  'KYC Update',
  'Task Scam',
  'QR Phishing',
  'Rogue Mandate',
];

export interface FirewallInspection {
  raw_input: string;
  is_uri: boolean;
  mode: IntentMode;
  pa: string;
  pn_raw: string;
  pn_stripped: boolean;
  sanitized_payee_display: string;
  normalized_skeleton: string;
  homoglyph_detected: boolean;
  matched_brand: string | null;
  matched_brand_score: number;
  mcc: string | null;
  signature_present: boolean;
  referrer: ReferrerSource;
  collect_or_mandate_blocked: boolean;
  lure_keywords: string[];
  firewall_warnings: string[];
  firewall_risk: number;
}

export interface VelocityMetrics {
  txns_last_60s: number;
  unique_receivers_60s: number;
  receiver_inflows_60s: number;
  passthrough_delta_sec: number | null;
  passthrough_ratio?: number | null;
  mule_hop_detected: boolean;
  vpa_frozen: boolean;
}

export interface AnalyzeResponse {
  event_id: string;
  vpa: string;
  amount: number;
  risk_score_01: number;
  risk_score_100: number;
  tier: RiskTier;
  action: InterventionAction;
  blocklisted: boolean;
  blocklist_reason: string | null;
  latency_ms: number;
  firewall: FirewallInspection;
  velocity: VelocityMetrics;
  model_scores: {
    classifier: number;
    pytorch_mlp: number;
    tensorflow_autoencoder: number;
    xgboost_gbdt: number;
    isolation_forest: number;
    mule_graph: number;
  };
  shap_attributions: FeatureContribution[];
  reasons: string[];
  created_at: string;
}

export interface BlocklistEntry {
  vpa: string;
  reason: string;
  source: 'community_forum' | 'report_1930' | 'mule_freeze' | 'manual';
  confirmations: number;
  added_at: string;
}

export interface ForumReportRecord {
  id: number;
  scammer_vpa: string;
  category: ScamCategory;
  amount_lost: number;
  utr: string;
  narrative: string;
  reporter_alias: string;
  upvotes: number;
  synced_to_blocklist: boolean;
  created_at: string;
}

export interface Report1930Record {
  id: number;
  dossier_ref: string;
  victim_name: string;
  victim_phone: string;
  victim_upi: string;
  scammer_vpa: string;
  amount_lost: number;
  utr: string;
  category: ScamCategory;
  incident_timestamp: string;
  narrative: string;
  risk_score_100: number | null;
  shap_summary: FeatureContribution[];
  created_at: string;
}

export interface DossierHandoff {
  scammer_vpa: string;
  amount_lost: number;
  utr?: string;
  category?: ScamCategory;
  narrative?: string;
  risk_score_100?: number | null;
  shap_summary?: FeatureContribution[];
}

export interface MuleGraphNode {
  id: string;
  label: string;
  role: 'victim' | 'mule' | 'cashout';
  frozen: boolean;
  amount_in: number;
  amount_out: number;
}

export interface MuleGraphEdge {
  from: string;
  to: string;
  amount: number;
  delta_sec: number;
  hop_index: number;
  blocked: boolean;
  timestamp: string;
}

export interface MuleSimulationResult {
  simulation_id: string;
  triggered_at: string;
  total_window_sec: number;
  passthrough_delta_sec: number;
  unique_receivers_60s: number;
  frozen_vpas: string[];
  summary: string;
  nodes: MuleGraphNode[];
  edges: MuleGraphEdge[];
}

export interface IntelEventRecord {
  id: number;
  event_id: string;
  vpa: string;
  amount: number;
  risk_score_01: number;
  tier: RiskTier;
  action: InterventionAction;
  latency_ms: number;
  referrer: ReferrerSource;
  mode: IntentMode;
  matched_brand: string | null;
  shap_attributions: FeatureContribution[];
  reasons: string[];
  created_at: string;
}

export interface IntelRecentResponse {
  events: IntelEventRecord[];
  avg_latency_ms: number;
  latest_latency_ms: number;
  p50_latency_ms?: number;
  p95_latency_ms?: number;
  p99_latency_ms?: number;
  frozen_vpas: Array<{ vpa: string; reason: string; frozen_at: string }>;
  graph: { nodes: MuleGraphNode[]; edges: MuleGraphEdge[] };
  blocklist_count: number;
  forum_count: number;
  dossier_count: number;
}

export interface ThresholdMetrics {
  threshold: number;
  tp: number;
  fp: number;
  tn: number;
  fn: number;
  tpr: number;
  fpr: number;
  precision: number;
  recall: number;
  f1: number;
  accuracy: number;
}

export interface ModelEvaluationReport {
  samples_evaluated: number;
  positive_rate_pct: number;
  feedback_incorporated: number;
  retrain_active: boolean;
  ensemble_roc_auc: number;
  ensemble_pr_auc: number;
  mlp_roc_auc: number;
  classifier_roc_auc: number;
  brier_score?: number;
  optimal_threshold?: number;
  optimal_f1?: number;
  feature_importances?: Array<{
    feature: string;
    label: string;
    importance_pct: number;
  }>;
  summary: Array<{
    id: string;
    name: string;
    roc_auc: number;
    pr_auc: number;
    f1_at_50: number;
    precision_at_50: number;
    recall_at_50: number;
  }>;
  roc_points: Array<{
    threshold: number;
    fpr_pct: number;
    ensemble_tpr: number;
    mlp_tpr: number;
    classifier_tpr: number;
    baseline: number;
  }>;
  threshold_sweep: ThresholdMetrics[];
  calibration: Array<{
    bin: string;
    count: number;
    avg_predicted: number;
    actual_fraud_rate: number;
  }>;
}

export interface AdversarialVectorResult {
  id: string;
  name: string;
  category: string;
  expected: 'BLOCK' | 'PAUSE_OR_BLOCK' | 'ALLOW';
  tier: RiskTier;
  risk_score_100: number;
  latency_ms: number;
  skeleton: string;
  matched_brand: string | null;
  passed: boolean;
  primary_signal: string;
}

export interface AdversarialSuiteResult {
  ran_at: string;
  total_vectors: number;
  passed_count: number;
  catch_rate_pct: number;
  avg_latency_ms: number;
  results: AdversarialVectorResult[];
}

export type WebhookEventType =
  | 'high_risk_intent'
  | 'mule_freeze'
  | 'blocklist_sync'
  | 'test_ping';

export interface MerchantApiKeyItem {
  id: number;
  label: string;
  key_prefix: string;
  scopes: string[];
  active: boolean;
  usage_count: number;
  last_used_at: string | null;
  created_at: string;
}

export interface WebhookSubscriptionItem {
  id: number;
  label: string;
  url: string;
  secret_preview: string;
  events: WebhookEventType[];
  active: boolean;
  last_status: number | null;
  last_triggered_at: string | null;
  created_at: string;
}

export interface WebhookDeliveryItem {
  id: number;
  webhook_id: number;
  webhook_label: string;
  event_type: WebhookEventType;
  target_url: string;
  status_code: number | null;
  ok: boolean;
  latency_ms: number;
  error: string | null;
  delivered_at: string;
}

export interface SystemReadinessReport {
  service: string;
  node_env: string;
  uptime_sec: number;
  persistence: {
    engine: string;
    durable_across_restarts: boolean;
    cloud_db_connected: boolean;
  };
  integrations: {
    active_api_keys: number;
    total_api_keys: number;
    active_webhooks: number;
    total_webhooks: number;
    ws_clients: number;
  };
  endpoints: Record<string, string>;
  timestamp: string;
}



