## How to use it

1. Go on a hunt.
2. Return to a safe room.
3. Run `eqcheck` and click the [wear] links to upgrade your equipment.
4. Run `invclean plan` to see what would be sold.
5. Run `invclean keep <id>` for anything you want to keep.
6. At a shop, run `invclean clean` to sell the rest. Items the shop refuses go on a REFUSED list: mark the ones you want gone with `invclean mark <id>` (or leave them and try another shop).
7. Anywhere, run `invclean dispose` to drop and sacrifice everything you marked (it shows a confirmation screen first).
8. Repeat.

### If something looks wrong

- `invclean stop` aborts a run.
- `invclean log` shows what it did.
- `invclean marks` shows what is marked.
- `invclean unmark <id>` changes your mind.
- `aard status` shows the state of the inventory data.
- `aard help` lists everything.
