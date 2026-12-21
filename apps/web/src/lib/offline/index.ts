import { useSyncExternalStore } from "react";
import { getSnapshot, subscribe, type OfflineSnapshot } from "./store";

/**
 * The offline store, as jobs' field screens use it (seam agreed by mail, slice (j)).
 * See store.ts for the rules it keeps.
 */
export {
  addNote,
  addPhoto,
  addTime,
  clearPartUsed,
  deviceId,
  DOCUMENT_NO_SIGNAL,
  documentsFor,
  finish,
  isPhone,
  OfflineError,
  openDocument,
  partsUsedOn,
  photoUrl,
  setPartUsed,
  syncNow,
  takeOut,
  takeOutWorkOrder,
  type AllocatedPart,
  type Answer,
  type CrewMember,
  type ListPart,
  type Note,
  type OfflineDocument,
  type OfflineJob,
  type OfflineSnapshot,
  type Packet,
  type PacketDocument,
  type PacketParts,
  type PartUsed,
  type PhotoInfo,
  type SyncState,
  type TimeEntry,
} from "./store";
export { PHOTO_LONG_SIDE } from "./photo";

/** Everything the field screens show: the jobs on this tablet, sync state, online or not. */
export function useOffline(): OfflineSnapshot {
  return useSyncExternalStore(subscribe, getSnapshot, getSnapshot);
}

/** True while the app is connected to the database: the browser says online and the server answered. */
export function useOnline(): boolean {
  return useOffline().online;
}
