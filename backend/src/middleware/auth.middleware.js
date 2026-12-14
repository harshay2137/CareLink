import jwt from "jsonwebtoken";
import User from "../models/user.model.js";
import { audit } from "../lib/audit.js";

export const protectRoute = async (req, res, next) => {
  try {
    const token = req.cookies.jwt;

    if (!token) {
      return res.status(401).json({ message: "Unauthorized - No Token Provided" });
    }

    let decoded;
    try {
      decoded = jwt.verify(token, process.env.JWT_SECRET);
    } catch {
      // expired session (automatic logoff) or a forged token
      audit(req, "auth.token", { outcome: "denied", reason: "invalid_or_expired_token" });
      return res.status(401).json({ message: "Session expired, please log in again" });
    }

    const user = await User.findById(decoded.userId).select("-password");

    if (!user) {
      return res.status(401).json({ message: "Unauthorized" });
    }

    req.user = user;

    next();
  } catch (error) {
    console.log("Error in protectRoute middleware: ", error.message);
    res.status(500).json({ message: "Internal server error" });
  }
};
