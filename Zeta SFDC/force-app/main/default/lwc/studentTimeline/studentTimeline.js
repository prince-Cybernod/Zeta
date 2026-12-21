import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { NavigationMixin } from 'lightning/navigation';
import { RefreshEvent } from 'lightning/refresh';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getTimeline from '@salesforce/apex/StudentTimelineController.getTimeline';
import saveLike from '@salesforce/apex/StudentTimelineController.setLike';

const LOAD_ERROR = 'Unable to load the notes and tasks. Refresh the page to try again.';
const LIKE_ERROR = 'Unable to save the like. Try again.';
const NOTE = { kind: 'Note', icon: 'standard:note' };
const OPEN_TASK = { kind: 'Open task', icon: 'standard:task' };
const COMPLETED_TASK = { kind: 'Completed task', icon: 'standard:task' };

// Only tasks have isOpen.
const look = ({ isOpen }) => (isOpen ? OPEN_TASK : isOpen === false ? COMPLETED_TASK : NOTE);

export default class StudentTimeline extends NavigationMixin(LightningElement) {
  @api recordId;
  entries = [];
  error;
  loading = true;
  timeline;
  isWriting = false;
  // The note whose reply box is open.
  replyingTo;

  @wire(getTimeline, { recordId: '$recordId' })
  loadTimeline(result) {
    this.timeline = result;
    const { data, error } = result;
    this.loading = !(data || error);
    this.error = error ? error.body?.message || LOAD_ERROR : undefined;
    this.entries = (data ?? []).map((entry) => ({ ...entry, ...look(entry) }));
  }

  get title() {
    return this.entries.length ? `Student notes and tasks (${this.entries.length})` : 'Student notes and tasks';
  }

  get isEmpty() {
    return !this.loading && !this.entries.length;
  }

  get rows() {
    return this.entries.map((entry) => ({
      ...entry,
      isReplying: entry.id === this.replyingTo,
      likeAction: entry.likedByMe ? 'Unlike' : 'Like',
      likeClass: entry.likedByMe ? 'like liked' : 'like',
      likeTitle: entry.likeCount ? `${entry.likeCount} ${entry.likeCount === 1 ? 'like' : 'likes'}` : 'Like'
    }));
  }

  // One box at a time: a new note at the top, or a reply under a note.
  openNote() {
    this.replyingTo = undefined;
    this.isWriting = true;
  }

  openReply(event) {
    this.isWriting = false;
    this.replyingTo = event.currentTarget.dataset.id;
  }

  closeNote() {
    this.isWriting = false;
    this.replyingTo = undefined;
  }

  noteSaved() {
    this.closeNote();
    this.refresh();
    this.dispatchEvent(new RefreshEvent());
  }

  // The button changes at once; if saving fails it changes back and says so.
  toggleLike(event) {
    const noteId = event.currentTarget.dataset.id;
    const liked = !this.entries.find(({ id }) => id === noteId).likedByMe;
    this.showLike(noteId, liked);
    saveLike({ noteId, liked }).then(
      // Reloads the saved copy of the list, so the like is still right after leaving the page.
      () => refreshApex(this.timeline).catch(() => {}),
      (error) => {
        this.showLike(noteId, !liked);
        this.dispatchEvent(new ShowToastEvent({ title: error.body?.message || LIKE_ERROR, variant: 'error' }));
      }
    );
  }

  showLike(noteId, liked) {
    this.entries = this.entries.map((entry) => {
      if (entry.id !== noteId) {
        return entry;
      }
      return { ...entry, likedByMe: liked, likeCount: (entry.likeCount ?? 0) + (liked ? 1 : -1) };
    });
  }

  refresh() {
    this.loading = true;
    // A failed refresh shows through the wire's error.
    return refreshApex(this.timeline)
      .catch(() => {})
      .finally(() => {
        this.loading = false;
      });
  }

  openSource(event) {
    this[NavigationMixin.Navigate]({
      type: 'standard__recordPage',
      attributes: { recordId: event.currentTarget.dataset.id, actionName: 'view' }
    });
  }
}
