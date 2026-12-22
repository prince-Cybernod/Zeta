import { LightningElement, api } from 'lwc';
import saveNote from '@salesforce/apex/StudentTimelineController.addNote';
import saveReply from '@salesforce/apex/StudentTimelineController.addReply';
import findStaff from '@salesforce/apex/StudentTimelineController.findStaff';
import saveEdit from '@salesforce/apex/StudentTimelineController.editNote';

const SAVE_ERROR = 'Unable to save. Try again.';
const SEARCH_ERROR = 'Unable to search for staff. Try again.';
// "@" and up to two words typed right before the cursor.
const TAG_SEARCH = /(?:^|\s)@([^\s@]+(?: [^\s@]*)?)$/;
const SEARCH_DELAY = 250;
const CURSOR_KEYS = new Set(['ArrowLeft', 'ArrowRight', 'Home', 'End', 'PageUp', 'PageDown']);
const OPTION = 'option slds-media slds-media_center slds-listbox__option slds-listbox__option_plain slds-media_small';
// "@Name" not followed by a letter or digit, so "@Ana Lee" never matches the start of "@Ana Leeds".
const wholeTag = (name) => new RegExp(`@${name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(?![\\p{L}\\p{N}_])`, 'gu');

// SFR-215: the box for a new note, a reply to noteId, or an edit of noteId when editText is set. Type @ to tag staff.
export default class StudentNoteBox extends LightningElement {
  // The record the note is on: tagging checks who can open it.
  @api recordId;
  @api noteId;
  // Editing: the note's text, with each tag as "@Name", and the people tagged in it.
  @api editText;
  @api editTags;
  note = '';
  noteError;
  saving = false;
  // Staff found for the "@" being typed, and the people picked so far.
  people = [];
  activeIndex = -1;
  tagged = [];
  search;
  searchTimer;
  focused = false;

  connectedCallback() {
    this.note = this.editText ?? '';
    this.tagged = this.editTags ?? [];
  }

  renderedCallback() {
    if (!this.focused) {
      this.focused = true;
      const box = this.template.querySelector('textarea');
      box.value = this.note;
      box.focus();
    }
  }

  disconnectedCallback() {
    clearTimeout(this.searchTimer);
  }

  get label() {
    if (this.editText) {
      return 'Save';
    }
    return this.noteId ? 'Comment' : 'Add note';
  }

  get placeholder() {
    return this.noteId && !this.editText ? 'Write a comment. Type @ to tag someone.' : 'Write a note. Type @ to tag someone.';
  }

  get cannotSave() {
    return this.saving || !this.note.trim();
  }

  get hasPeople() {
    return this.people.length > 0;
  }

  get activeId() {
    return this.people[this.activeIndex]?.id;
  }

  get options() {
    return this.people.map((person, index) => ({
      ...person,
      cannotOpen: !person.canOpen,
      ariaDisabled: String(!person.canOpen),
      ariaSelected: String(index === this.activeIndex),
      className: `${OPTION}${index === this.activeIndex ? ' active' : ''}${person.canOpen ? '' : ' unavailable'}`
    }));
  }

  typeNote(event) {
    const box = event.target;
    this.note = box.value;
    this.findPeople(box.value.slice(0, box.selectionStart), box.selectionStart);
  }

  findPeople(textBeforeCursor, end) {
    clearTimeout(this.searchTimer);
    const term = textBeforeCursor.match(TAG_SEARCH)?.[1] ?? '';
    const search = term.length > 1 ? { term, start: end - term.length - 1, end } : undefined;
    this.search = search;
    if (!search) {
      this.people = [];
      return;
    }
    // Wait for a pause in typing before searching.
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    this.searchTimer = setTimeout(async () => {
      try {
        const people = await findStaff({ recordId: this.recordId, searchText: search.term });
        if (search === this.search) {
          this.noteError = undefined;
          this.people = people;
          this.activeIndex = people.findIndex((person) => person.canOpen);
        }
      } catch (error) {
        this.noteError = error.body?.message || SEARCH_ERROR;
      }
    }, SEARCH_DELAY);
  }

  pickWithKeys(event) {
    if (!this.hasPeople) {
      return;
    }
    const choices = this.people.flatMap((person, index) => (person.canOpen ? [index] : []));
    const position = choices.indexOf(this.activeIndex);
    if (event.key === 'Escape') {
      this.closePeople();
    } else if (CURSOR_KEYS.has(event.key)) {
      // The cursor leaves the "@" being typed, so a pick would replace the wrong text.
      this.closePeople();
      return;
    } else if (event.key === 'ArrowDown' && choices.length) {
      this.activeIndex = choices[(position + 1) % choices.length];
    } else if (event.key === 'ArrowUp' && choices.length) {
      this.activeIndex = choices[(position - 1 + choices.length) % choices.length];
    } else if ((event.key === 'Enter' || event.key === 'Tab') && this.activeIndex >= 0) {
      this.pick(this.people[this.activeIndex]);
    } else {
      return;
    }
    event.preventDefault();
  }

  pickWithMouse(event) {
    // Keeps the cursor in the box.
    event.preventDefault();
    const person = this.people.find(({ id }) => id === event.currentTarget.dataset.id);
    if (person.canOpen) {
      this.pick(person);
    }
  }

  pick(person) {
    const { start, end } = this.search;
    const tag = `@${person.name} `;
    const box = this.template.querySelector('textarea');
    this.note = this.note.slice(0, start) + tag + this.note.slice(end);
    box.value = this.note;
    box.setSelectionRange(start + tag.length, start + tag.length);
    this.tagged = [...this.tagged, person];
    this.closePeople();
  }

  closePeople() {
    clearTimeout(this.searchTimer);
    this.search = undefined;
    this.people = [];
  }

  // Each "@Name" picked from the list becomes {userId}, which the server saves as a real tag.
  get noteWithTags() {
    return [...this.tagged]
      .sort((a, b) => b.name.length - a.name.length)
      .reduce((text, person) => text.replace(wholeTag(person.name), `{${person.id}}`), this.note.trim());
  }

  async save() {
    this.saving = true;
    this.noteError = undefined;
    try {
      if (this.editText) {
        await saveEdit({ noteId: this.noteId, body: this.noteWithTags });
      } else if (this.noteId) {
        await saveReply({ noteId: this.noteId, body: this.noteWithTags });
      } else {
        await saveNote({ recordId: this.recordId, body: this.noteWithTags });
      }
      this.dispatchEvent(new CustomEvent('saved'));
    } catch (error) {
      this.noteError = error.body?.message || SAVE_ERROR;
    } finally {
      this.saving = false;
    }
  }

  cancel() {
    this.closePeople();
    this.dispatchEvent(new CustomEvent('cancel'));
  }
}
