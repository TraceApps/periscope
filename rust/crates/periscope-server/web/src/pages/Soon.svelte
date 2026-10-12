<script>
  import { t } from '../lib/i18n.js';
  let { title } = $props();
</script>

<h1>{title}</h1>
<p class="muted" style="margin-top: 8px">{t('setupPageLater')}</p>
