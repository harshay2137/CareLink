// Audit trail for access to protected health information (PHI).
// Records who did what, to which record, when, from where, and whether it was allowed
// (HIPAA Security Rule §164.312(b), "Audit controls").
//
// Each event is one JSON line on stdout. Fluent Bit ships the backend's logs to a
// KMS-encrypted CloudWatch log group that is kept for 6 years.
// NEVER put message text, images, passwords or tokens in an audit event.

const clientIp = (req) =>
  req?.headers?.["x-forwarded-for"]?.split(",")[0].trim() || req?.socket?.remoteAddress || null;

export const audit = (req, action, details = {}) => {
  const entry = {
    log_type: "audit",
    timestamp: new Date().toISOString(),
    action,
    outcome: details.outcome || "success",
    actor_id: req?.user?._id?.toString() || details.actorId || null,
    actor_role: req?.user?.role || details.actorRole || null,
    target_id: details.targetId ? String(details.targetId) : null,
    source_ip: req ? clientIp(req) : details.ip || null,
    request_id: req?.headers?.["x-amzn-trace-id"] || null, // added by the ALB
  };
  if (details.reason) entry.reason = details.reason;
  console.log(JSON.stringify(entry));
};
