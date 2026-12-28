# create_json_labels.sh :  SLAYER's Spiking Tiny YOLO code uses JSON
# labels rather than the file format used by Ultralytics YOLO. This 
# script creates JSON labels from Ultralytics YOLO labels; you give it
# the dataset created by make_dataset.sh and it will create a JSON
# label file equivalent for each Ultralytics YOLO label file.

# Make sure an argument was given

if test $# -ne 1
then
  echo \
    usage: \
    sh create_json_labels.sh \
    fred_dir 1>&2
  exit 1
fi

# Make sure the directory exists

if ! test -d $1
then
  echo \
    error: \
    bad fred directory 1>&2
  exit 2 
fi

# Iterate over all the label files in FRED

fred=$1

for lf in `find $fred -type f -name '*.txt'`
do

  # We use awk to construct an ed command
  # which creates the JSON label file

  awk 'BEGIN {

    cmd = "echo '\''a\n"

    cmd = cmd "["
    cmd = cmd "{"
    cmd = cmd "\"labels\":["

    if (getline) {

      do {

        x = $2 * 1280
        y = $3 * 720
        w = $4 * 1280
        h = $5 * 720

        x1 = x - w / 2
        y1 = y - h / 2
        x2 = x + w / 2
        y2 = y + h / 2

        cmd = cmd "{"
        cmd = cmd "\"box2d\":{"
        cmd = cmd "\"x1\":" x1 ","
        cmd = cmd "\"y1\":" y1 ","
        cmd = cmd "\"x2\":" x2 ","
        cmd = cmd "\"y2\":" y2
        cmd = cmd "},"
        cmd = cmd "\"category\":\"drone\""
        cmd = cmd "}"

        if (getline) {
          cmd = cmd ","
        } else {
          cmd = cmd "],"
          done = "yes"
        }

      } while (!done)

    } else {
      cmd = cmd "],"
    }

    # This is the data file (image)

    df = FILENAME
    sub(/.*\//, "", df)
    sub(/txt/, "png", df)

    cmd = cmd "\"name\":\"" df "\""
    cmd = cmd "}"
    cmd = cmd "]\n"
    cmd = cmd ".\n"

    # This is the JSON label file

    f = FILENAME
    sub(/txt/, "json", f)

    cmd = cmd "w " f "'\'' | ed -s"

    # Run the command

    # system(cmd)
    print cmd

  }' $lf

  break

done
