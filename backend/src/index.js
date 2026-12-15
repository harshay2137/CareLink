import express from "express";
import dotenv from "dotenv";
import cookieParser from "cookie-parser";
import cors from "cors";
import { rateLimit } from "express-rate-limit";

import { connectDB } from "./lib/db.js";

import authRoutes from "./routes/auth.route.js";
import messageRoutes from "./routes/message.route.js";
import healthRoutes from "./routes/health.route.js";
import { app, server } from "./lib/socket.js";

// Load environment variables from .env file
dotenv.config();

const PORT = process.env.PORT;

app.disable("x-powered-by");
app.set("trust proxy", 1); // behind the AWS ALB: use X-Forwarded-For for the client IP

// Images are sent as base64 in JSON (up to 5 MB each)
app.use(express.json({ limit: "8mb" }));
app.use(cookieParser());
app.use(
  cors({
    origin: process.env.NODE_ENV === "production" 
      ? ["http://localhost:8080", "http://localhost"] 
      : "http://localhost:5173",
    credentials: true,
  })
);

// Slow down password guessing on login/signup
const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 20,
  standardHeaders: "draft-8",
  legacyHeaders: false,
  message: { message: "Too many attempts, please try again in 15 minutes" },
});
app.use("/api/auth/login", authLimiter);
app.use("/api/auth/signup", authLimiter);

app.use("/api/auth", authRoutes);
app.use("/api/messages", messageRoutes);
app.use("/health", healthRoutes);

// The frontend is served by its own nginx container, so the API only answers /api, /socket.io and /health.
app.use((req, res) => res.status(404).json({ message: "Not found" }));

server.listen(PORT, () => {
  console.log("server is running on PORT:" + PORT);
  connectDB();
});
