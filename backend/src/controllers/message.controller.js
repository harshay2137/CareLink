import mongoose from "mongoose";
import User from "../models/user.model.js";
import Message from "../models/message.model.js";

import { audit } from "../lib/audit.js";
import { canCommunicate, contactFilter } from "../lib/careTeam.js";
import { uploadImage, presentUser, presentMessage } from "../lib/storage.js";
import { getReceiverSocketId, io } from "../lib/socket.js";

const MAX_TEXT_LENGTH = 5000;

// Loads the other participant and checks the care-team rules
const loadCounterpart = async (req, res, otherId, action) => {
  if (!mongoose.isValidObjectId(otherId)) {
    res.status(400).json({ error: "Invalid user id" });
    return null;
  }
  const other = await User.findById(otherId).select("-password");
  if (!other) {
    res.status(404).json({ error: "User not found" });
    return null;
  }
  if (!canCommunicate(req.user, other)) {
    audit(req, action, { targetId: otherId, outcome: "denied", reason: "not_in_care_team" });
    res.status(403).json({ error: "You are not allowed to contact this user" });
    return null;
  }
  return other;
};

export const getUsersForSidebar = async (req, res) => {
  try {
    const users = await User.find(contactFilter(req.user)).select("-password");
    audit(req, "contacts.list");

    res.status(200).json(await Promise.all(users.map(presentUser)));
  } catch (error) {
    console.error("Error in getUsersForSidebar: ", error.message);
    res.status(500).json({ error: "Internal server error" });
  }
};

export const getMessages = async (req, res) => {
  try {
    const { id: userToChatId } = req.params;
    const myId = req.user._id;

    if (!(await loadCounterpart(req, res, userToChatId, "messages.read"))) return;

    const messages = await Message.find({
      $or: [
        { senderId: myId, receiverId: userToChatId },
        { senderId: userToChatId, receiverId: myId },
      ],
    });
    audit(req, "messages.read", { targetId: userToChatId });

    res.status(200).json(await Promise.all(messages.map(presentMessage)));
  } catch (error) {
    console.log("Error in getMessages controller: ", error.message);
    res.status(500).json({ error: "Internal server error" });
  }
};

export const sendMessage = async (req, res) => {
  try {
    const { text, image } = req.body;
    const { id: receiverId } = req.params;
    const senderId = req.user._id;

    if (!text && !image) return res.status(400).json({ error: "Message is empty" });
    if (text && String(text).length > MAX_TEXT_LENGTH) {
      return res.status(400).json({ error: `Message is longer than ${MAX_TEXT_LENGTH} characters` });
    }

    if (!(await loadCounterpart(req, res, receiverId, "messages.send"))) return;

    let imageKey;
    if (image) {
      imageKey = await uploadImage(image, `messages/${senderId}`);
    }

    const newMessage = new Message({
      senderId,
      receiverId,
      text,
      image: imageKey,
    });

    await newMessage.save();
    audit(req, "messages.send", { targetId: receiverId });

    const presented = await presentMessage(newMessage);
    const receiverSocketId = getReceiverSocketId(receiverId);
    if (receiverSocketId) {
      io.to(receiverSocketId).emit("newMessage", presented);
    }

    res.status(201).json(presented);
  } catch (error) {
    console.log("Error in sendMessage controller: ", error.message);
    res.status(error.status || 500).json({ error: error.status ? error.message : "Internal server error" });
  }
};
