;;;; Loaded first by the build's SBCL (PKGBUILD's _image), before upstream's own build script; its work
;;;; is a save hook, run just before each Lem image is saved, in the build directory. A saved image keeps
;;;; the paths it was built with; these are the ones Lem uses at run time, moved to where package()
;;;; installs them:
;;;;  - each foreign library loaded from the build tree (qlot's cache, Lem's own) is copied to ./lib and
;;;;    reopened from /usr/lib/lem/;
;;;;  - the SDL2 frontend's fonts and icons are looked for in /usr/share/lem/sdl2/;
;;;;  - micros, which Lem's lisp-mode loads into an external Lisp (M-x slime), is copied to ../lem-micros -
;;;;    outside Lem's tree, which ASDF searches - and its system pointed at /usr/share/lem/micros/.
;;;; Lem sets up a Quicklisp of its own on each user's first start, from the network; without the
;;;; network it stops there with a backtrace. Here that failure is said in the echo area and the editor
;;;; starts: the next start tries again (Lem retries while the dist is missing).
;;;; And the debugger is on again, as in upstream's images (the build runs with it off, so an error
;;;; fails the build). Plain Common Lisp and SBCL here: nothing else is loaded yet when this file is.

(defun relocate-copy (from to)
  (with-open-file (in from :element-type '(unsigned-byte 8))
    (with-open-file (out to :element-type '(unsigned-byte 8) :direction :output :if-exists :supersede)
      (let ((buffer (make-array 65536 :element-type '(unsigned-byte 8))))
        (loop for n = (read-sequence buffer in)
              while (plusp n)
              do (write-sequence buffer out :end n))))))

(defun relocate-foreign-libraries ()
  (ensure-directories-exist "lib/")
  (let ((seen '()))   ; (name . from) of each library moved
    (dolist (object sb-alien::*shared-objects*)
      (let ((from (sb-alien::shared-object-namestring object)))
        (when (and (plusp (length from))
                   (char= (char from 0) #\/)
                   (not (and (> (length from) 5) (string= "/usr/" from :end2 5))))
          (let* ((name (file-namestring from))
                 (to (concatenate 'string "/usr/lib/lem/" name))
                 (other (cdr (assoc name seen :test #'string=))))
            (when (and other (string/= other from))
              (error "two foreign libraries are named ~a: ~a and ~a" name other from))
            (unless other
              (push (cons name from) seen)
              (relocate-copy from (concatenate 'string "lib/" name)))
            (format t "relocated ~a -> ~a~%" from to)
            (setf (sb-alien::shared-object-namestring object) to
                  (sb-alien::shared-object-pathname object) (pathname to))))))))

(defun relocate-sdl2-resources ()
  ;; only in the SDL2 image; the ncurses one has no fonts to find
  (when (find-package "LEM-SDL2/RESOURCE")
    (let ((symbol (find-symbol "*RESOURCE-DIRECTORY*" "LEM-SDL2/RESOURCE")))
      (unless symbol
        (error "the SDL2 frontend has no lem-sdl2/resource:*resource-directory*"))
      (setf (symbol-value symbol) #p"/usr/share/lem/sdl2/"))))

(defun relocate-micros ()
  (let* ((asdf (find-package "ASDF"))
         (system (funcall (find-symbol "FIND-SYSTEM" asdf) "micros" nil)))
    (unless system
      (error "Lem's image has no micros system"))
    (let ((from (namestring (funcall (find-symbol "SYSTEM-SOURCE-DIRECTORY" asdf) system))))
      ;; the second image finds micros where the first left it: the same files
      (unless (probe-file "../lem-micros/micros.asd")
        (unless (zerop (sb-ext:process-exit-code
                        (sb-ext:run-program "/usr/bin/cp" (list "-rT" from "../lem-micros/") :output t :error t)))
          (error "micros could not be copied from ~a" from)))
      (funcall (fdefinition (list 'setf (find-symbol "SYSTEM-SOURCE-FILE" asdf)))
               #p"/usr/share/lem/micros/micros.asd" system)
      (format t "relocated ~a -> /usr/share/lem/micros/~%" from))))

(defun relocate-quicklisp-offline ()
  (let ((name (find-symbol "INIT-QUICKLISP" "LEM-CORE")))
    (unless (and name (fboundp name))
      (error "Lem has no lem-core::init-quicklisp"))
    (sb-int:encapsulate
     name 'lem-arch-offline
     (lambda (function &rest args)
       (handler-case (apply function args)
         (error (condition)
           (ignore-errors
            (funcall (find-symbol "MESSAGE" "LEM")
                     "Quicklisp not set up (~a): no network? Lem tries again at its next start." condition))
           nil))))))

(push (lambda ()
        (relocate-foreign-libraries)
        (relocate-quicklisp-offline)
        (relocate-sdl2-resources)
        (relocate-micros)
        (sb-ext:enable-debugger))
      sb-ext:*save-hooks*)
