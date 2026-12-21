/**
 * The tablet's own storage (IndexedDB "hbs-offline"). Four stores:
 *   jobs     one record per check-out on this device (key: checkoutId)
 *   photos   the shrunk JPEG of each photo (key: photo id), with its checkoutId
 *   answers  the server's answer to each check-in that landed (key: checkinId), no photos
 *   documents (slice 5.4) each file in a packet's documents (key: <checkoutId>/<documentId>), with its
 *            checkoutId, so the tablet opens it with no signal; deleted with its job
 *
 * Plain IndexedDB, no library. Every write that must happen together (the answer saved AND the
 * local copies deleted) is one transaction: either both happen or neither.
 */

export const DB_NAME = "hbs-offline";
const DB_VERSION = 2; // 2: the documents store (slice 5.4); an older device adds it on open

export type StoreName = "jobs" | "photos" | "answers" | "documents";

let opening: Promise<IDBDatabase> | null = null;

export function openDb(): Promise<IDBDatabase> {
  opening ??= new Promise<IDBDatabase>((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, DB_VERSION);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains("jobs")) db.createObjectStore("jobs", { keyPath: "checkoutId" });
      if (!db.objectStoreNames.contains("photos")) {
        db.createObjectStore("photos", { keyPath: "id" }).createIndex("byCheckout", "checkoutId");
      }
      if (!db.objectStoreNames.contains("answers")) db.createObjectStore("answers", { keyPath: "checkinId" });
      if (!db.objectStoreNames.contains("documents")) {
        db.createObjectStore("documents", { keyPath: "key" }).createIndex("byCheckout", "checkoutId");
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => {
      opening = null;
      reject(req.error ?? new Error("IndexedDB open failed"));
    };
  });
  return opening;
}

function done(tx: IDBTransaction): Promise<void> {
  return new Promise((resolve, reject) => {
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error ?? new Error("IndexedDB write failed"));
    tx.onabort = () => reject(tx.error ?? new Error("IndexedDB write aborted"));
  });
}

function result<T>(req: IDBRequest<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error ?? new Error("IndexedDB read failed"));
  });
}

export async function getAll<T>(store: StoreName): Promise<T[]> {
  const db = await openDb();
  return result(db.transaction(store, "readonly").objectStore(store).getAll() as IDBRequest<T[]>);
}

export async function getOne<T>(store: StoreName, key: string): Promise<T | undefined> {
  const db = await openDb();
  return result(db.transaction(store, "readonly").objectStore(store).get(key) as IDBRequest<T | undefined>);
}

/** Run `work` inside one read-write transaction over `stores`; resolves when it has committed. */
export async function write(stores: StoreName[], work: (tx: IDBTransaction) => void): Promise<void> {
  const db = await openDb();
  const tx = db.transaction(stores, "readwrite");
  const finished = done(tx);
  work(tx);
  await finished;
}

/** Delete every key the index finds (inside a transaction already open on that store). */
export function deleteByIndex(tx: IDBTransaction, store: StoreName, index: string, value: string): void {
  const req = tx.objectStore(store).index(index).openKeyCursor(IDBKeyRange.only(value));
  req.onsuccess = () => {
    const cursor = req.result;
    if (!cursor) return;
    tx.objectStore(store).delete(cursor.primaryKey);
    cursor.continue();
  };
}
