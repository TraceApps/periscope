import { mount } from 'svelte';
import './app.css';
import App from './App.svelte';
import { apply } from './lib/appearance.svelte.js';

// The chosen look first, so the page never shows the wrong one.
apply();
mount(App, { target: document.getElementById('app') });
