import { mountAvatar } from "open-bot-avatar/dom";
import { fluffy } from "open-bot-avatar/materials/fluffy";
import { glass } from "open-bot-avatar/materials/glass";
import catalog from "./avatar-catalog.json";

const root = document.getElementById("avatar");
const slots = [];
const definitions = new Map(catalog.map(shape => [shape.id, shape]));
const materials = { flat: "flat", fluffy, glass };

// Reuse mounts when a selection or preview changes.
window.configureAvatars = (items, active, reduced, state = "idle") => {
    root.style.gridTemplateRows = "repeat(" + items.length + ", 1fr)";
    while (slots.length > items.length) {
        const { host, avatar } = slots.pop();
        avatar.destroy();
        host.remove();
    }
    items.forEach(({ id, color, material, eyes }, index) => {
        const shape = definitions.get(id) ?? definitions.get("sprout");
        const scale = eyes === "small" ? 0.74 : eyes === "large" ? 1.26 : 1;
        const definition = scale === 1 ? shape : {
            ...shape, eyes: { ...shape.eyes, scale: shape.eyes.scale * scale }
        };
        const options = {
            definition, color, material: materials[material] ?? "flat",
            eyeColor: "#17211D", depth: 6, mood: eyes === "happy" ? "happy" : "neutral",
            state, still: !active, reducedMotion: reduced ? true : "system",
            followPointer: false, label: definition.name
        };
        if (slots[index]) {
            slots[index].avatar.update(options);
        } else {
            const host = document.createElement("div");
            host.className = "mascot";
            root.appendChild(host);
            slots.push({ host, avatar: mountAvatar(host, options) });
        }
    });
    if (!active || reduced) window.aimAvatars(null);
};

let idleTimer;
window.aimAvatars = (point) => {
    clearTimeout(idleTimer);
    if (point) idleTimer = setTimeout(() => window.aimAvatars(null), 1600);
    // Positive Y is down in Open Bot and in the top-left pill coordinate system.
    for (const { host, avatar } of slots) {
        const box = point && host.getBoundingClientRect();
        const lookAt = point && {
            x: Math.tanh((point.x - box.left - box.width / 2) / 23),
            y: Math.tanh((point.y - box.top - box.height / 2) / 22)
        };
        avatar.update({ lookAt });
    }
};
