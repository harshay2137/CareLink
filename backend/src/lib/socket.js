import { Server } from "socket.io";
import http from "http";
import express from "express";
import jwt from "jsonwebtoken";
import { audit } from "./audit.js";

const app = express();
const server = http.createServer(app);

const io = new Server(server, {
  cors: {
    origin: ["http://localhost:5173"], // local development only; production is same-origin
    credentials: true,
  },
});

export function getReceiverSocketId(userId) {
  return userSocketMap[userId];
}

// used to store online users
const userSocketMap = {}; // {userId: socketId}

const readCookie = (header, name) =>
  header
    ?.split(";")
    .map((c) => c.trim())
    .find((c) => c.startsWith(`${name}=`))
    ?.slice(name.length + 1);

// Authenticate every WebSocket with the same session cookie as the REST API.
// (The original app trusted a userId sent by the browser, so anyone could
// pretend to be another user and receive their messages.)
io.use((socket, next) => {
  try {
    const token = readCookie(socket.handshake.headers.cookie, "jwt");
    const decoded = jwt.verify(token, process.env.JWT_SECRET);
    socket.userId = String(decoded.userId);
    next();
  } catch {
    audit(null, "socket.connect", {
      outcome: "denied",
      reason: "invalid_or_missing_session",
      ip: socket.handshake.headers["x-forwarded-for"] || socket.handshake.address,
    });
    next(new Error("unauthorized"));
  }
});

io.on("connection", (socket) => {
  const userId = socket.userId;
  userSocketMap[userId] = socket.id;

  // io.emit() is used to send events to all the connected clients
  io.emit("getOnlineUsers", Object.keys(userSocketMap));

  socket.on("disconnect", () => {
    if (userSocketMap[userId] === socket.id) delete userSocketMap[userId];
    io.emit("getOnlineUsers", Object.keys(userSocketMap));
  });
});

export { io, app, server };
