<!-- A settings row's icon in its neutral tile, as the app's (settings_widgets.dart
     _RowIcon: 30 px, the small radius, a 17 px icon in the secondary text
     color). Its row has the class "tiled" (app.css): the tile sits at its
     start, the row's own content beside it, whatever that row's layout. -->
<script>
  import Icon from './Icon.svelte';

  let { icon } = $props();
</script>

<span class="row-tile" aria-hidden="true"><Icon name={icon} size={17} /></span>
