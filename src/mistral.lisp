(ql:quickload :mistral-api-system)

(in-package #:cambeno.mistral)

(defvar *mistral-server-url* "https://api.mistral.ai/v1/chat/completions")

(defvar *debug-skynet* nil "Set to T to see raw JSON requests and responses.")


(defun cont-cambeno (response)
  "Extract content from the API response, returning the last expression."
  (let* ((choices (cadr (assoc :choices response)))
         (message (cdr (assoc :message choices))))
    (or (cdr (assoc :content message))
        (error "Content not found in the response....interesting"))))

(defun query-mistral (prompt
		      &key (temperature 0.7) (top-p 0.9)
		      (frequency-penalty 1.1) (max-tokens 1024)
		      (return-stats nil) (grammar nil))

  "Sends a completion request to the Mistral-API server. Returns (values content timings)."
  (let* ((request-body-alist `(("model" . "mistral-small-latest")
			       ("messages" . (((:role . "system")
					       (:content . ,prompt))))
			       ("max_tokens" . ,max-tokens)
			       ("temperature" . ,temperature)
			       ("frequency_penalty" . ,frequency-penalty)
			       ("top_p" . ,top-p))))
    (when grammar
      (push `("response_format" . ,grammar) request-body-alist))
;;; ( :type . "json_object" | "json_schema")
    (let* ((request-body (cl-json:encode-json-to-string request-body-alist)))
      (when *debug-skynet*
	(format t "~%[DEBUG] Request Body: ~A~%" request-body))

      (multiple-value-bind (response-bytes status)
	  (drakma:http-request *mistral-server-url*
			       :method :post
			       :content request-body
			       :accept "application/json"
			       :content-type "application/json"
			       :additional-headers (mistral-api.utils.auth:make-authorization
						    (uiop:getenv "MISTRAL_API_KEY")))
	(cond
	  ;; API refused the request (rate limit, auth, bad request...):
	  ;; surface the status code and the API's own message instead of
	  ;; trying to parse an error object as a chat response.
	  ((or (null response-bytes)
	       (not (and (>= status 200) (< status 300))))
	   (let ((api-message (when response-bytes
				(ignore-errors
				  (cdr (assoc :message
					      (cl-json:decode-json-from-string
					       (flexi-streams:octets-to-string response-bytes
									       :external-format :utf-8))))))))
	     (error "Mistral API request failed (HTTP ~A): ~A" status (or api-message "no response body"))))
	  (t
	   (let* ((response-string (flexi-streams:octets-to-string response-bytes :external-format :utf-8))
		  (json-response (cl-json:decode-json-from-string response-string))
		  (content (cont-cambeno json-response))
		  (timings (cdr (assoc :usage json-response))))
	     (when *debug-skynet*
	       (format t "[DEBUG] Raw Response: ~A~%" response-string))
	     (if return-stats
		 (values content timings)
		 content))))))))


;(cambeno.middleware:extract-all-sexps
; (query-mistral "Compute the first 10 prime numbers using Lisp."))



(defun mistral-test-performance (&optional (prompt "Write a short poem about Lisp."))
  "Runs a query and prints tokens-per-second statistics."
  (multiple-value-bind (content timings)
      (query-mistral prompt :return-stats t :frequency-penalty 1.1)

    (let ((p-tps   (cdr (assoc :prompt--tokens timings)))        ;Right Here.
          (g-tps   (cdr (assoc :predicted--per--second timings))) ;Right Here.
          (p-count (cdr (assoc :prompt--tokens timings)))         ;;;
          (g-count (cdr (assoc :completion--tokens timings))))    ;;;
      
      (format t "~%--- Performance Stats ---~%")
      (format t "Prompt tokens: ~A (~,2F tokens/s)~%" (or p-count 0) (or p-tps 0.0))
      (format t "Gen tokens:    ~A (~,2F tokens/s)~%" (or g-count 0) (or g-tps 0.0))
      (format t "--- Response ---~%~A~%~%" content)
      (values g-tps timings))))

;(mistral-test-performance)
