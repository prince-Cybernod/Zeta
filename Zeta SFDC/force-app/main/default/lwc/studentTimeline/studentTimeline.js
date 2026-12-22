import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { NavigationMixin } from 'lightning/navigation';
import { encodeDefaultFieldValues } from 'lightning/pageReferenceUtils';
import { RefreshEvent } from 'lightning/refresh';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getTimeline from '@salesforce/apex/StudentTimelineController.getTimeline';
import saveLike from '@salesforce/apex/StudentTimelineController.setLike';

const LOAD_ERROR = 'Unable to load the notes and tasks. Refresh the page to try again.';
const LIKE_ERROR = 'Unable to save the like. Try again.';
const NOTE = { kind: 'Note', icon: 'standard:note' };
const OPEN_TASK = { kind: 'Open task', icon: 'standard:task', isTask: true, taskTag: 'Open', tagClass: 'slds-badge tag tag-open' };
const COMPLETED_TASK = { kind: 'Completed task', icon: 'standard:task', isTask: true, taskTag: 'Closed', tagClass: 'slds-badge tag tag-closed' };

// Only tasks have isOpen.
const look = ({ isOpen }) => (isOpen ? OPEN_TASK : isOpen === false ? COMPLETED_TASK : NOTE);

export default class StudentTimeline extends NavigationMixin(LightningElement) {
  @api recordId;
  entries = [];
  error;
  loading = true;
  timeline;
  isWriting = false;
  // The note whose reply box is open, and the note or comment whose edit box is open.
  replyingTo;
  editing;

  @wire(getTimeline, { recordId: '$recordId' })
  loadTimeline(result) {
    this.timeline = result;
    const { data, error } = result;
    this.loading = !(data || error);
    this.error = error ? error.body?.message || LOAD_ERROR : undefined;
    this.entries = (data ?? []).map((entry) => ({ ...entry, ...look(entry) }));
  }

  get title() {
    return this.entries.length ? `Student Notes and Tasks (${this.entries.length})` : 'Student Notes and Tasks';
  }

  get isEmpty() {
    return !this.loading && !this.entries.length;
  }

  get rows() {
    return this.entries.map((entry) => ({
      ...entry,
      isReplying: entry.id === this.replyingTo,
      isEditing: entry.id === this.editing,
      comments: entry.comments.map((comment) => ({ ...comment, isEditing: comment.id === this.editing })),
      taskName: entry.subject || entry.kind,
      likeAction: entry.likedByMe ? 'Unlike' : 'Like',
      likeText: entry.likeCount ? `${entry.likeCount} ${entry.likeCount === 1 ? 'like' : 'likes'}` : null
    }));
  }

  add(event) {
    if (event.detail.value === 'task') {
      this.newTask();
    } else {
      this.openNote();
    }
  }

  // Salesforce's own new-task form, already linked to this record.
  newTask() {
    this[NavigationMixin.Navigate]({
      type: 'standard__objectPage',
      attributes: { objectApiName: 'Task', actionName: 'new' },
      state: { defaultFieldValues: encodeDefaultFieldValues({ WhatId: this.recordId }), navigationLocation: 'RELATED_LIST' }
    });
  }

  openNote() {
    this.showBox({ isWriting: true });
  }

  // The menu on a note (Like, Comment or Edit) or on the user's own comment (Edit).
  act(event) {
    const noteId = event.currentTarget.dataset.id;
    const choice = event.detail.value;
    if (choice === 'like') {
      this.toggleLike(noteId);
    } else {
      this.showBox(choice === 'edit' ? { editing: noteId } : { replyingTo: noteId });
    }
  }

  closeNote() {
    this.showBox({});
  }

  // One box at a time: a new note at the top, a reply on a note, or an edit of a note or comment.
  showBox({ isWriting = false, replyingTo, editing }) {
    Object.assign(this, { isWriting, replyingTo, editing });
  }

  noteSaved() {
    this.closeNote();
    this.refresh();
    this.dispatchEvent(new RefreshEvent());
  }

  // The like changes at once; if saving fails it changes back and says so.
  toggleLike(noteId) {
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

  openRecord(event) {
    event.preventDefault();
    this[NavigationMixin.Navigate]({
      type: 'standard__recordPage',
      attributes: { recordId: event.currentTarget.dataset.id, actionName: 'view' }
    });
  }
}
