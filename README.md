# Adapt Unrealistic Values

MoveApps

Github repository: *github.com/movestore/Filter-Unrealistic-Values*

## Description
Replaces unrealistic values of a selected event attribute with NA, the mean or median of the realistic values, or a value you choose.

## Documentation
Tracking data sometimes contain values that cannot be true, for example a time gap of several days between two locations, or a speed that the animal can never reach. Such values distort later calculations, for example daily flight durations or average speeds.

This App lets you pick one event attribute and describe which of its values are unrealistic, for example all values outside an accepted range, or values that are one of a list of known error codes. For every event with an unrealistic value, only that value is replaced. By default it is set to "not available", so that later Apps simply ignore it. The location itself and all its other information stay in the data, and all other events are left unchanged.

**Events are never removed, and removal is left to the App [Remove Outliers](https://www.moveapps.org/apps/browser/637ddbfe-96f6-414b-a4c8-54dfc63a1d89).**

You can also mark the events whose value was replaced, and you get a table of all replaced values and a plot of the values, so you can check the result.

### Application scope
#### Generality of App usability
This App was developed for any taxonomic group and any kind of tracking data.

#### Required data properties
Any location data. The selected attribute must be an event attribute (numbers, timestamps or text), not a track attribute.

### Input type
`move2::move2_loc`

### Output type
`move2::move2_loc`

### Artefacts
`adapted_values.csv`: table of all replaced values, with the track, the timestamp, the attribute, the old value and the new value. If no value was replaced, the table only contains the column names.

`<attribute>_distribution.png`: histogram of the original values of the selected attribute, with the unrealistic (adapted) values in red, the realistic ones in grey, the accepted limits or values as red dashed lines, and the number of realistic and adapted values. Only produced for numeric and timestamp attributes.

### Settings
`Data Attribute` (`attr`): the event attribute to check, spelled as in the data. Default: none, must be set.

`The value is unrealistic when it...` (`filter_con`): the condition that marks a value as unrealistic. Default: `is outside the accepted range`.
- `is outside the accepted range`: below the minimum or above the maximum accepted value (numbers and timestamps only).
- `is one of` / `is not one of these values`: compared with the comma-separated list in `Value(s)`.
- `==`, `!=`, `>`, `>=`, `<`, `<=`: compared with `Value(s)` (`>`, `>=`, `<`, `<=` for numbers and timestamps only).
- `contains this text`: contains the text in `Value(s)`, not case-sensitive (text only).

`Minimum accepted value` (`min_val`) and `Maximum accepted value` (`max_val`): limits of the accepted range; values equal to a limit are realistic, and either can be left empty. Default: empty.

`Value(s)` (`filter_val`): the value or comma-separated values for all other conditions. Default: empty.

Numbers are read in the unit of the attribute (e.g. m/s for ground speed); timestamps must be in UTC, `YYYY-mm-dd HH:MM:SS`.

`Adapt value to` (`setto`): what replaces each unrealistic value: `NA` (recommended, later Apps ignore it), the `mean` or `median` of the realistic values (numbers and timestamps only), or `a fixed value`. Default: `NA`.

`Fixed value` (`set_val`): the value used for `a fixed value`; it must fit the attribute. Default: empty.

`Mark adapted values` (`add_flag`): adds the attribute `<Data Attribute>_adapted`. Default: `false`.

### Changes in output data
The unrealistic values of the selected attribute are replaced as set in `Adapt value to`.

If `Mark adapted values` is ticked, the event attribute `<Data Attribute>_adapted` is added: `TRUE` where the value was replaced, `FALSE` otherwise. If this attribute already exists from an earlier run of this App, newly replaced values are added to it.

### Errors and null handling
**Setting `Data Attribute`:** small spelling differences (upper/lower case, spaces, dots or hyphens, e.g. `ground.speed` for `ground_speed`) are corrected, with a warning in the logs. Otherwise, an unknown name stops the App with an error suggesting similar names ("Did you mean ...?"). The timestamp and track ID attributes cannot be adapted.

**Other settings:** the App stops with an error if the condition does not fit the attribute type (e.g. `>` on text, `contains` on numbers), if a needed value is missing or invalid, if the minimum is larger than the maximum, or if `mean`/`median` is used on text.

**Logs:** before adapting, the App logs an overview of the attribute (range or most frequent values, number of NA). It warns if a given value does not occur in the data, or if all values are unrealistic, which usually means a wrong unit, limit or list.

**NA values** are never treated as unrealistic. If no value is unrealistic, the data are returned unchanged. If the input data contain no locations, the App returns NULL.

**Common error:** a threshold in another unit than the attribute's (e.g. km/h instead of m/s). Check the unit in the logs and the distribution plot.

### Technical details
- Built on `move2` and `units` (`bit64` for 64-bit whole numbers such as IDs).
- The whole data set is processed at once; mean and median are calculated over all tracks together.
- Replacement values keep the unit, time zone or type of the attribute; for categories a new level is added if needed.
- No events are added or removed; their order, coordinates, projection and time zone are not changed.
