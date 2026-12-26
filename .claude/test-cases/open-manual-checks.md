# Open manual checks

Nobody did these checks with a real mouse. They are not part of the gate. On 2026-12-26 the person decided to merge ticket 11 without them and to check them later.

The steps are in `.claude/test-cases/results/11.md`. When a check is done, move its row back to the test cases of the ticket and write the result.

| ID | Check | Expected | State |
|---|---|---|---|
| T11-16 | Drop an image and a PDF at the same time | Both are stored | An agent did not drag files from Finder. Do steps 4 and 5 below |
| T11-17 | Click on an image, then Escape | It opens large and closes | Only on the older build of 9060abe, and not again on f26301b: an accessibility press on `drop-bug.png` opened the image large, and an Escape event sent only to that process closed it. Not proved: a real click. Do step 6 below |
| T11-55 | Drag the first item of three with the mouse. An Agent adds an item at the top during the drag. Release below the last item | The dragged item is last, and the item of the Agent stays at the top | An agent did not use the real mouse. The command of step 8 was proved on a temporary board with the app open and no drag: the item came at the top of the file and of the panel after 10 seconds, and the other items stayed. Do step 8 below |
