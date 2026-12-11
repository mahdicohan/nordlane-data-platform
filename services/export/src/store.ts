import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { GetObjectCommand, NoSuchKey, PutObjectCommand, S3Client } from "@aws-sdk/client-s3";

// Where exported files and export state are written: an S3 bucket, or a local folder
// when no AWS emulation is available (LAKE_BACKEND=local).
export interface ObjectStore {
  get(key: string): Promise<string | undefined>;
  put(key: string, body: Uint8Array | string): Promise<void>;
}

export class S3Store implements ObjectStore {
  private readonly client: S3Client;
  private readonly bucket: string;

  constructor(bucket: string) {
    this.bucket = bucket;
    // LocalStack sets AWS_ENDPOINT_URL in Lambda containers; path-style addressing
    // avoids bucket subdomains, which the emulator's hostname does not resolve.
    this.client = new S3Client({ forcePathStyle: Boolean(process.env.AWS_ENDPOINT_URL) });
  }

  async get(key: string): Promise<string | undefined> {
    try {
      const result = await this.client.send(new GetObjectCommand({ Bucket: this.bucket, Key: key }));
      return await result.Body?.transformToString();
    } catch (error) {
      if (error instanceof NoSuchKey) return undefined;
      throw error;
    }
  }

  async put(key: string, body: Uint8Array | string): Promise<void> {
    await this.client.send(new PutObjectCommand({ Bucket: this.bucket, Key: key, Body: body }));
  }
}

export class FileStore implements ObjectStore {
  private readonly root: string;

  constructor(root: string) {
    this.root = root;
  }

  async get(key: string): Promise<string | undefined> {
    try {
      return await readFile(join(this.root, key), "utf8");
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code === "ENOENT") return undefined;
      throw error;
    }
  }

  async put(key: string, body: Uint8Array | string): Promise<void> {
    const path = join(this.root, key);
    await mkdir(dirname(path), { recursive: true });
    await writeFile(path, body);
  }
}
