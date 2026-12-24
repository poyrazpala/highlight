// Small PDFs for the tests, written out by hand so that no binary files are kept here.
import { createHash } from "node:crypto";

const md5 = (...parts) => createHash("md5").update(Buffer.concat(parts)).digest();

function rc4(key, data) {
  const s = Array.from({ length: 256 }, (_, i) => i);
  for (let i = 0, j = 0; i < 256; i++) {
    j = (j + s[i] + key[i % key.length]) & 255;
    [s[i], s[j]] = [s[j], s[i]];
  }
  let i = 0, j = 0;
  return Buffer.from(data.map((byte) => {
    i = (i + 1) & 255;
    j = (j + s[i]) & 255;
    [s[i], s[j]] = [s[j], s[i]];
    return byte ^ s[(s[i] + s[j]) & 255];
  }));
}

const PADDING = Buffer.from("28BF4E5E4E758A4164004E56FFFA01082E2E00B6D0683E802F0CA9FE6453697A", "hex");
const padded = (password) => Buffer.concat([Buffer.from(password, "latin1"), PADDING]).subarray(0, 32);

/// pages: [{ lines: ["text", …], rotate: 0 | 90, userUnit, scanned }]
export function makePDF(pages, { password } = {}) {
  const id = Buffer.alloc(16, 7);
  const permissions = Buffer.from([0xfc, 0xff, 0xff, 0xff]);
  let owner, key;
  if (password) {
    owner = rc4(md5(padded(password)).subarray(0, 5), padded(password));
    key = md5(padded(password), owner, permissions, id).subarray(0, 5);
  }

  const objects = [null, null, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"];
  const kids = [];
  for (const { lines = [], rotate = 0, userUnit = 1, scanned = false } of pages) {
    // A page stored on its side and turned upright by the reader, as scanners and slides do.
    const place = (n) => (rotate === 90 ? `0 1 -1 0 ${100 + n * 40} 60` : `1 0 0 1 60 ${700 - n * 40}`);
    const content = scanned
      ? "0.8 g 60 300 400 300 re f"
      : lines.map((line, n) => `BT /F1 20 Tf ${place(n)} Tm (${line.replace(/[\\()]/g, "\\$&")}) Tj ET`).join("\n");
    objects.push(Buffer.from(content, "latin1"));
    const stream = objects.length;
    objects.push(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Rotate ${rotate} /UserUnit ${userUnit} ` +
      `/Resources << /Font << /F1 3 0 R >> >> /Contents ${stream} 0 R >>`);
    kids.push(`${objects.length} 0 R`);
  }
  objects[0] = "<< /Type /Catalog /Pages 2 0 R >>";
  objects[1] = `<< /Type /Pages /Kids [${kids.join(" ")}] /Count ${kids.length} >>`;
  if (password) {
    objects.push(`<< /Filter /Standard /V 1 /R 2 /P -4 /O <${owner.toString("hex")}> ` +
      `/U <${rc4(key, PADDING).toString("hex")}> >>`);
  }

  const parts = [Buffer.from("%PDF-1.6\n")];
  let length = parts[0].length;
  const add = (...pieces) => pieces.forEach((piece) => {
    const bytes = Buffer.from(piece);
    parts.push(bytes);
    length += bytes.length;
  });
  const offsets = objects.map((body, i) => {
    const offset = length;
    const number = i + 1;
    add(`${number} 0 obj\n`);
    if (Buffer.isBuffer(body)) {
      const own = Buffer.from([number & 255, (number >> 8) & 255, number >> 16, 0, 0]);
      const bytes = password ? rc4(md5(key, own).subarray(0, 10), body) : body;
      add(`<< /Length ${bytes.length} >>\nstream\n`, bytes, "\nendstream");
    } else {
      add(body);
    }
    add("\nendobj\n");
    return offset;
  });
  const start = length;
  add(`xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`);
  add(offsets.map((offset) => `${String(offset).padStart(10, "0")} 00000 n \n`).join(""));
  add(`trailer\n<< /Size ${objects.length + 1} /Root 1 0 R /ID [<${id.toString("hex")}> <${id.toString("hex")}>]` +
    `${password ? ` /Encrypt ${objects.length} 0 R` : ""} >>\nstartxref\n${start}\n%%EOF\n`);
  return Buffer.concat(parts);
}
