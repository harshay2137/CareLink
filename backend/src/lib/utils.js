import jwt from "jsonwebtoken";

// Short sessions limit exposure on shared or unattended devices
// (HIPAA §164.312(a)(2)(iii), "Automatic logoff"). Default: 30 minutes.
export const SESSION_TTL_MINUTES = Number(process.env.SESSION_TTL_MINUTES || 30);

export const cookieOptions = () => ({
  httpOnly: true, // prevent XSS attacks cross-site scripting attacks
  sameSite: "strict", // CSRF attacks cross-site request forgery attacks
  // COOKIE_SECURE lets the app run over plain HTTP (e.g. an ALB without a TLS certificate)
  secure: process.env.COOKIE_SECURE
    ? process.env.COOKIE_SECURE === "true"
    : process.env.NODE_ENV !== "development",
});

export const generateToken = (userId, res) => {
  const token = jwt.sign({ userId }, process.env.JWT_SECRET, {
    expiresIn: `${SESSION_TTL_MINUTES}m`,
  });

  res.cookie("jwt", token, { ...cookieOptions(), maxAge: SESSION_TTL_MINUTES * 60 * 1000 });

  return token;
};
