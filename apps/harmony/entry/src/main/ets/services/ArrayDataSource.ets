export class ArrayDataSource<T> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];
  private identity: ((item: T) => string) | null = null;
  constructor(items: T[] = [], identity: ((item: T) => string) | null = null) {
    this.items = items;
    this.identity = identity;
  }
  totalCount(): number { return this.items.length; }
  getData(index: number): T { return this.items[index]; }
  registerDataChangeListener(listener: DataChangeListener): void {
    if (!this.listeners.includes(listener)) this.listeners.push(listener);
  }
  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index = this.listeners.indexOf(listener);
    if (index >= 0) this.listeners.splice(index, 1);
  }
  reset(items: T[]): void {
    if (this.items === items) return;
    // Preserve existing LazyForEach nodes and the active scroll gesture as pages arrive.
    if (this.items.length === 0 || items.length === 0) {
      this.items = items;
      for (const listener of this.listeners) {
        listener.onDataReloaded();
      }
      return;
    }
    const added: number[] = [];
    const changed: number[] = [];
    let previous = 0;
    for (let index = 0; index < items.length; index++) {
      const oldItem = this.items[previous];
      if (previous < this.items.length) {
        if (items[index] === oldItem) {
          previous++;
          continue;
        }
        if (this.identity !== null && this.identity(items[index]) === this.identity(oldItem)) {
          previous++;
          continue;
        }
      }
      added.push(index);
    }
    const retainsPrevious = previous === this.items.length;
    this.items = items;
    if (retainsPrevious && added.length === 0 && changed.length === 0) return;
    const batchReload = !retainsPrevious || added.length > 48 || changed.length > 32;
    for (const listener of this.listeners) {
      if (!batchReload) {
        for (const index of added) listener.onDataAdd(index);
        for (const index of changed) listener.onDataChange(index);
      } else {
        listener.onDataReloaded();
      }
    }
  }
  notifyChange(index: number): void {
    if (index < 0 || index >= this.items.length) return;
    for (const listener of this.listeners) {
      listener.onDataChange(index);
    }
  }
  /** 专供 ArkUI LazyForEach.onMove 回调使用：仅同步底层数组顺序，避免重复触发 onDataMove 导致双移位。 */
  moveSilent(from: number, to: number): void {
    if (from < 0 || from >= this.items.length || to < 0 || to >= this.items.length || from === to) return;
    const moved = this.items.splice(from, 1)[0];
    this.items.splice(to, 0, moved);
  }
  snapshot(): T[] {
    return this.items.slice();
  }
  reload(): void {
    for (const listener of this.listeners) {
      listener.onDataReloaded();
    }
  }
}
