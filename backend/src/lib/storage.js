// Images (profile photos, photos shared in a consultation) can contain PHI, so they
// are stored in a private S3 bucket in your own AWS account, encrypted with a KMS key.
// The browser only ever gets short-lived pre-signed URLs.
// AWS credentials come from EKS Pod Identity: there are no access keys in the app.
import { S3Client, PutObjectCommand, GetObjectCommand } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import crypto from "crypto";

const BUCKET = process.env.PHI_BUCKET;
const URL_TTL_SECONDS = 15 * 60;
const MAX_IMAGE_BYTES = 5 * 1024 * 1024;

const s3 = new S3Client({ region: process.env.AWS_REGION });

const httpError = (status, message) => Object.assign(new Error(message), { status });

export const uploadImage = async (dataUrl, prefix) => {
  if (!BUCKET) throw httpError(500, "Image storage is not configured");

  const match = /^data:(image\/(png|jpe?g|gif|webp));base64,(.+)$/s.exec(dataUrl || "");
  if (!match) throw httpError(400, "Only PNG, JPEG, GIF or WEBP images are allowed");

  const body = Buffer.from(match[3], "base64");
  if (body.length > MAX_IMAGE_BYTES) throw httpError(413, "Image must be 5 MB or smaller");

  const ext = match[2] === "jpeg" ? "jpg" : match[2];
  const key = `${prefix}/${crypto.randomUUID()}.${ext}`;

  // The bucket's default encryption (SSE-KMS) encrypts the object at rest
  await s3.send(new PutObjectCommand({ Bucket: BUCKET, Key: key, Body: body, ContentType: match[1] }));
  return key;
};

export const signedUrl = async (key) => {
  if (!key) return key;
  if (/^https?:\/\//.test(key) || key.startsWith("/")) return key; // public/default images
  return getSignedUrl(s3, new GetObjectCommand({ Bucket: BUCKET, Key: key }), {
    expiresIn: URL_TTL_SECONDS,
  });
};

const plain = (doc) => (doc?.toObject ? doc.toObject() : { ...doc });

export const presentUser = async (user) => {
  const u = plain(user);
  delete u.password;
  u.profilePic = await signedUrl(u.profilePic);
  return u;
};

export const presentMessage = async (message) => {
  const m = plain(message);
  m.image = await signedUrl(m.image);
  return m;
};
