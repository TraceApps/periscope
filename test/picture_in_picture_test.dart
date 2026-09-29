import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/picture_in_picture.dart';

void main() {
  test('the small window keeps the desktop’s shape, within reason', () {
    expect(PictureInPicture.miniSize(1920, 1080), (width: 480, height: 270));
    // Two screens side by side: a letterbox, not a sliver.
    expect(PictureInPicture.miniSize(7680, 1080).height, 133);
    // A portrait desktop is kept square rather than towering.
    expect(PictureInPicture.miniSize(1080, 2340), (width: 480, height: 480));
    expect(PictureInPicture.miniSize(0, 0), (width: 480, height: 270));
  });
}
