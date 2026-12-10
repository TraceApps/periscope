import { mount } from 'svelte';
import './tokens.css';
import './app.css';
import App from './App.svelte';
import { apply } from './lib/appearance.svelte.js';
import { register } from './lib/pwa.js';
import { animateDialogClosing } from './lib/dialog-motion.js';

animateDialogClosing();

// The chosen look first, so the page never shows the wrong one.
apply();
mount(App, { target: document.getElementById('app') });
register();
